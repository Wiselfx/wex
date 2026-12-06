//! Sessions, windows and split layouts, as data. No I/O: [`crate::host::Host`] starts and
//! closes blocks and calls these to place them, then sends the [`Change`]s as events.
//!
//! Invariants: a window's layout always holds at least one block (a window whose last
//! block leaves closes); a block is in at most one window of all sessions; every window's
//! focused block is in its layout; a zoomed block is in its window's layout.

use serde::{Deserialize, Serialize};
use wex_protocol::{
    ids::{BlockId, SessionId, SplitId, WindowId},
    session::{
        FocusDirection, LayoutNode, LayoutSplit, Rect, SessionSummary, SessionView, Side,
        SplitDirection, WindowView,
    },
};

pub const MAX_SESSIONS: usize = 32;
pub const MAX_WINDOWS: usize = 32;
pub const MAX_WINDOW_BLOCKS: usize = 16;
const LABEL_MAX: usize = 128;
const EPSILON: f64 = 1e-6;

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum LayoutError {
    #[error("no such session: {0}")]
    SessionNotFound(SessionId),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    BadRequest(String),
    #[error("{0}")]
    Limit(String),
}

type Result<T> = std::result::Result<T, LayoutError>;

/// What happened, for events.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Change {
    Created(SessionId),
    Destroyed(SessionId),
    View(SessionId, u64),
}

/// A layout tree: blocks at the leaves, splits inside.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum Node {
    Leaf(BlockId),
    Split(Box<Split>),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Split {
    pub id: SplitId,
    pub direction: SplitDirection,
    /// The `before` part's share.
    pub ratio: f64,
    pub before: Node,
    pub after: Node,
    /// The divider was dragged (`resize_pane`): a balance that keeps resized splits
    /// leaves it. A full balance clears it.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub resized: bool,
}

/// What a new split divides: one block's space, or a split's and everything under it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Anchor {
    Block(BlockId),
    Split(SplitId),
}

impl Anchor {
    pub fn parse(text: &str) -> Result<Self> {
        if let Ok(block) = text.parse() {
            Ok(Anchor::Block(block))
        } else if let Ok(split) = text.parse() {
            Ok(Anchor::Split(split))
        } else {
            Err(LayoutError::BadRequest(format!(
                "anchor {text:?} is not a block or split ID"
            )))
        }
    }
}

/// Where a block sat, to put it back after an undone close.
#[derive(Debug, Clone, PartialEq)]
pub struct Placement {
    pub session: SessionId,
    pub window: WindowId,
    /// The block beside it, and which side of it the block was on.
    pub neighbour: Option<(BlockId, SplitDirection, Side, f64)>,
}

pub fn check_ratio(ratio: Option<f64>) -> Result<f64> {
    match ratio {
        None => Ok(0.5),
        Some(r) if r.is_finite() && r > 0.0 && r < 1.0 => Ok(r),
        Some(r) => Err(LayoutError::BadRequest(format!(
            "ratio {r} is not between 0 and 1"
        ))),
    }
}

impl Node {
    /// A split of `before` and `after`.
    pub fn split(direction: SplitDirection, ratio: f64, before: Node, after: Node) -> Node {
        Node::Split(Box::new(Split {
            id: SplitId::new(),
            direction,
            ratio,
            before,
            after,
            resized: false,
        }))
    }

    /// Blocks in layout order: each split's `before` side first.
    pub fn leaves(&self) -> Vec<BlockId> {
        let mut out = Vec::new();
        self.collect(&mut out);
        out
    }

    fn collect(&self, out: &mut Vec<BlockId>) {
        match self {
            Node::Leaf(b) => out.push(*b),
            Node::Split(s) => {
                s.before.collect(out);
                s.after.collect(out);
            }
        }
    }

    pub fn contains(&self, block: BlockId) -> bool {
        match self {
            Node::Leaf(b) => *b == block,
            Node::Split(s) => s.before.contains(block) || s.after.contains(block),
        }
    }

    fn contains_split(&self, id: SplitId) -> bool {
        match self {
            Node::Leaf(_) => false,
            Node::Split(s) => {
                s.id == id || s.before.contains_split(id) || s.after.contains_split(id)
            }
        }
    }

    fn first(&self) -> BlockId {
        match self {
            Node::Leaf(b) => *b,
            Node::Split(s) => s.before.first(),
        }
    }

    fn last(&self) -> BlockId {
        match self {
            Node::Leaf(b) => *b,
            Node::Split(s) => s.after.last(),
        }
    }

    /// The layout without `block`: a split it was half of gives its place to the other
    /// half. None when nothing is left.
    pub fn without(self, block: BlockId) -> Option<Node> {
        match self {
            Node::Leaf(b) if b == block => None,
            Node::Leaf(b) => Some(Node::Leaf(b)),
            Node::Split(s) => {
                let Split {
                    id,
                    direction,
                    ratio,
                    before,
                    after,
                    resized,
                } = *s;
                match (before.without(block), after.without(block)) {
                    (Some(before), Some(after)) => Some(Node::Split(Box::new(Split {
                        id,
                        direction,
                        ratio,
                        before,
                        after,
                        resized,
                    }))),
                    (Some(n), None) | (None, Some(n)) => Some(n),
                    (None, None) => None,
                }
            }
        }
    }

    /// The block nearest `block` on the other side of the split it is half of, and how it
    /// sat: (neighbour, direction, side of `block`, ratio).
    pub fn neighbour(&self, block: BlockId) -> Option<(BlockId, SplitDirection, Side, f64)> {
        let Node::Split(s) = self else { return None };
        if s.before == Node::Leaf(block) {
            return Some((s.after.first(), s.direction, Side::Before, s.ratio));
        }
        if s.after == Node::Leaf(block) {
            return Some((s.before.last(), s.direction, Side::After, s.ratio));
        }
        s.before
            .neighbour(block)
            .or_else(|| s.after.neighbour(block))
    }

    /// Puts `new` beside `anchor`, in a new split that takes the anchor's place. False
    /// when the anchor is not in this layout (`new` is then left in place).
    pub fn insert(
        &mut self,
        anchor: Anchor,
        new: &mut Option<Node>,
        direction: SplitDirection,
        side: Side,
        ratio: f64,
    ) -> bool {
        let hit = match (&*self, anchor) {
            (Node::Leaf(b), Anchor::Block(a)) => *b == a,
            (Node::Split(s), Anchor::Split(a)) => s.id == a,
            _ => false,
        };
        if hit {
            let Some(new) = new.take() else { return false };
            let old = std::mem::replace(self, Node::Leaf(placeholder()));
            *self = match side {
                Side::Before => Node::split(direction, ratio, new, old),
                Side::After => Node::split(direction, ratio, old, new),
            };
            return true;
        }
        match self {
            Node::Leaf(_) => false,
            Node::Split(s) => {
                s.before.insert(anchor, new, direction, side, ratio)
                    || s.after.insert(anchor, new, direction, side, ratio)
            }
        }
    }

    /// Puts `new` where `old` is. False when `old` is not here.
    pub fn replace(&mut self, old: BlockId, new: BlockId) -> bool {
        match self {
            Node::Leaf(b) if *b == old => {
                *b = new;
                true
            }
            Node::Leaf(_) => false,
            Node::Split(s) => s.before.replace(old, new) || s.after.replace(old, new),
        }
    }

    /// Sets the ratio of the innermost `direction` split with `before` on its before side
    /// and `after` on its after side.
    fn resize(
        &mut self,
        direction: SplitDirection,
        before: BlockId,
        after: BlockId,
        ratio: f64,
    ) -> bool {
        let Node::Split(s) = self else { return false };
        if s.before.resize(direction, before, after, ratio)
            || s.after.resize(direction, before, after, ratio)
        {
            return true;
        }
        if s.direction == direction && s.before.contains(before) && s.after.contains(after) {
            s.ratio = ratio;
            s.resized = true;
            return true;
        }
        false
    }

    /// Panes side by side along `direction`: a leaf is one, a split along `direction`
    /// adds its parts, a split across it takes the larger part.
    fn extent(&self, direction: SplitDirection) -> usize {
        match self {
            Node::Leaf(_) => 1,
            Node::Split(s) if s.direction == direction => {
                s.before.extent(direction) + s.after.extent(direction)
            }
            Node::Split(s) => s.before.extent(direction).max(s.after.extent(direction)),
        }
    }

    /// Sets every split's ratio so panes side by side get equal shares. With
    /// `keep_resized`, splits whose divider was dragged keep their ratio; otherwise they
    /// are balanced too and count as not dragged.
    fn balance(&mut self, keep_resized: bool) {
        let Node::Split(s) = self else { return };
        if !(keep_resized && s.resized) {
            let before = s.before.extent(s.direction) as f64;
            let after = s.after.extent(s.direction) as f64;
            s.ratio = before / (before + after);
            s.resized = false;
        }
        s.before.balance(keep_resized);
        s.after.balance(keep_resized);
    }

    pub fn view(&self, rect: Rect) -> LayoutNode {
        match self {
            Node::Leaf(b) => LayoutNode {
                rect,
                block: Some(*b),
                split: None,
            },
            Node::Split(s) => {
                let (before, after) = divide(rect, s.direction, s.ratio);
                LayoutNode {
                    rect,
                    block: None,
                    split: Some(Box::new(LayoutSplit {
                        id: s.id,
                        direction: s.direction,
                        ratio: s.ratio,
                        before: s.before.view(before),
                        after: s.after.view(after),
                    })),
                }
            }
        }
    }

    /// Each block's rectangle within `rect`.
    pub fn rects(&self, rect: Rect, out: &mut Vec<(BlockId, Rect)>) {
        match self {
            Node::Leaf(b) => out.push((*b, rect)),
            Node::Split(s) => {
                let (before, after) = divide(rect, s.direction, s.ratio);
                s.before.rects(before, out);
                s.after.rects(after, out);
            }
        }
    }
}

fn placeholder() -> BlockId {
    BlockId::from_uuid(uuid::Uuid::nil())
}

fn divide(r: Rect, direction: SplitDirection, ratio: f64) -> (Rect, Rect) {
    match direction {
        SplitDirection::Horizontal => {
            let w = r.width * ratio;
            (
                Rect { width: w, ..r },
                Rect {
                    x: r.x + w,
                    width: r.width - w,
                    ..r
                },
            )
        }
        SplitDirection::Vertical => {
            let h = r.height * ratio;
            (
                Rect { height: h, ..r },
                Rect {
                    y: r.y + h,
                    height: r.height - h,
                    ..r
                },
            )
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Window {
    pub id: WindowId,
    /// `Window N`, N counting the session's windows from 1.
    picked_label: String,
    label: Option<String>,
    pub layout: Node,
    pub focused: BlockId,
    pub zoomed: Option<BlockId>,
}

impl Window {
    fn new(layout: Node, label: Option<String>, number: u32) -> Self {
        Self {
            id: WindowId::new(),
            picked_label: format!("Window {number}"),
            label,
            focused: layout.first(),
            layout,
            zoomed: None,
        }
    }

    fn label(&self) -> String {
        self.label
            .clone()
            .unwrap_or_else(|| self.picked_label.clone())
    }

    /// Focus on `block` (in this window); a zoom of another block ends.
    fn focus(&mut self, block: BlockId) {
        self.focused = block;
        if self.zoomed.is_some_and(|z| z != block) {
            self.zoomed = None;
        }
    }

    /// Takes `block` out; None when the window is left empty. Focus passes to its
    /// neighbour.
    fn remove(mut self, block: BlockId) -> Option<Window> {
        let neighbour = self.layout.neighbour(block).map(|n| n.0);
        self.layout = self.layout.without(block)?;
        if self.focused == block {
            self.focused = neighbour.unwrap_or_else(|| self.layout.first());
        }
        if self.zoomed == Some(block) {
            self.zoomed = None;
        }
        Some(self)
    }

    fn view(&self, active: bool) -> WindowView {
        WindowView {
            id: self.id,
            label: self.label(),
            is_active: active,
            focused_block: self.focused,
            zoomed_block: self.zoomed,
            layout: self.layout.view(Rect::FULL),
        }
    }
}

/// Saved as is for a restart (see [`Sessions::saved`]).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Session {
    pub id: SessionId,
    picked_label: String,
    label: Option<String>,
    pub windows: Vec<Window>,
    pub active: Option<WindowId>,
    pub revision: u64,
    windows_made: u32,
}

impl Session {
    fn label(&self) -> String {
        self.label
            .clone()
            .unwrap_or_else(|| self.picked_label.clone())
    }

    fn window(&self, id: WindowId) -> Result<&Window> {
        self.windows
            .iter()
            .find(|w| w.id == id)
            .ok_or_else(|| LayoutError::NotFound(format!("no window {id} in the session")))
    }

    fn window_mut(&mut self, id: WindowId) -> Result<&mut Window> {
        self.windows
            .iter_mut()
            .find(|w| w.id == id)
            .ok_or_else(|| LayoutError::NotFound(format!("no window {id} in the session")))
    }

    /// `window`, else the active window.
    fn pick_window(&self, window: Option<WindowId>) -> Result<WindowId> {
        match window {
            Some(id) => self.window(id).map(|w| w.id),
            None => self
                .active
                .ok_or_else(|| LayoutError::BadRequest("the session has no windows".into())),
        }
    }

    fn window_of(&self, block: BlockId) -> Option<WindowId> {
        self.windows
            .iter()
            .find(|w| w.layout.contains(block))
            .map(|w| w.id)
    }

    fn placed(&self, block: BlockId) -> Result<WindowId> {
        self.window_of(block).ok_or_else(|| {
            LayoutError::NotFound(format!("block {block} is not in a window of the session"))
        })
    }

    /// Removes a window; the one after it (or before, if last) becomes active.
    fn drop_window(&mut self, id: WindowId) -> Option<Window> {
        let index = self.windows.iter().position(|w| w.id == id)?;
        let window = self.windows.remove(index);
        if self.active == Some(id) {
            self.active = self
                .windows
                .get(index)
                .or_else(|| index.checked_sub(1).and_then(|i| self.windows.get(i)))
                .map(|w| w.id);
        }
        Some(window)
    }

    /// Takes `block` out of its window, closing the window when it empties.
    fn remove_block(&mut self, block: BlockId) -> Option<Placement> {
        let index = self.windows.iter().position(|w| w.layout.contains(block))?;
        let id = self.windows[index].id;
        let placement = Placement {
            session: self.id,
            window: id,
            neighbour: self.windows[index].layout.neighbour(block),
        };
        let window = self.windows[index].clone();
        match window.remove(block) {
            Some(w) => self.windows[index] = w,
            None => {
                self.drop_window(id);
            }
        }
        Some(placement)
    }

    pub fn block_count(&self) -> usize {
        self.windows.iter().map(|w| w.layout.leaves().len()).sum()
    }

    pub fn view(&self) -> SessionView {
        SessionView {
            id: self.id,
            label: self.label(),
            revision: self.revision,
            active_window: self.active,
            windows: self
                .windows
                .iter()
                .map(|w| w.view(self.active == Some(w.id)))
                .collect(),
        }
    }
}

#[derive(Debug, Default)]
pub struct Sessions {
    list: Vec<Session>,
    changes: Vec<Change>,
}

impl Sessions {
    /// Every session, to save for a restart.
    pub fn saved(&self) -> Vec<Session> {
        self.list.clone()
    }

    /// Puts saved sessions back after a restart, with the blocks `alive` keeps (the ones
    /// that started again). A window left without blocks goes; focus and zoom on a missing
    /// block move to the window's first block or end. Sessions beyond the limit are
    /// dropped.
    pub fn restore_saved(&mut self, saved: Vec<Session>, alive: impl Fn(BlockId) -> bool) {
        for mut session in saved {
            if self.list.len() >= MAX_SESSIONS || self.list.iter().any(|s| s.id == session.id) {
                continue;
            }
            session.windows.retain_mut(|window| {
                let mut layout = Some(window.layout.clone());
                for block in window.layout.leaves() {
                    if !alive(block) || self.list.iter().any(|s| s.window_of(block).is_some()) {
                        layout = layout.and_then(|l| l.without(block));
                    }
                }
                let Some(layout) = layout else { return false };
                window.layout = layout;
                if !window.layout.contains(window.focused) {
                    window.focused = window.layout.first();
                }
                if window.zoomed.is_some_and(|z| !window.layout.contains(z)) {
                    window.zoomed = None;
                }
                true
            });
            session.windows.truncate(MAX_WINDOWS);
            if !session
                .active
                .is_some_and(|a| session.windows.iter().any(|w| w.id == a))
            {
                session.active = session.windows.first().map(|w| w.id);
            }
            self.changes.push(Change::Created(session.id));
            self.list.push(session);
        }
    }

    /// Events for what changed since the last call.
    pub fn take_changes(&mut self) -> Vec<Change> {
        std::mem::take(&mut self.changes)
    }

    fn get(&self, id: SessionId) -> Result<&Session> {
        self.list
            .iter()
            .find(|s| s.id == id)
            .ok_or(LayoutError::SessionNotFound(id))
    }

    fn get_mut(&mut self, id: SessionId) -> Result<&mut Session> {
        self.list
            .iter_mut()
            .find(|s| s.id == id)
            .ok_or(LayoutError::SessionNotFound(id))
    }

    /// Records a change to session `id`'s view.
    fn changed(&mut self, id: SessionId) {
        if let Some(s) = self.list.iter_mut().find(|s| s.id == id) {
            s.revision += 1;
            let revision = s.revision;
            self.changes.push(Change::View(id, revision));
        }
    }

    /// Runs `f` on session `id`; a success counts as a change.
    fn edit<T>(&mut self, id: SessionId, f: impl FnOnce(&mut Session) -> Result<T>) -> Result<T> {
        let value = f(self.get_mut(id)?)?;
        self.changed(id);
        Ok(value)
    }

    pub fn list(&self) -> Vec<SessionSummary> {
        self.list
            .iter()
            .map(|s| SessionSummary {
                id: s.id,
                label: s.label(),
                revision: s.revision,
                windows: s.windows.len() as u32,
                blocks: s.block_count() as u32,
            })
            .collect()
    }

    pub fn view(&self, id: SessionId) -> Result<SessionView> {
        self.get(id).map(Session::view)
    }

    /// The session and window that show `block`.
    pub fn locate(&self, block: BlockId) -> Option<(SessionId, WindowId)> {
        self.list
            .iter()
            .find_map(|s| s.window_of(block).map(|w| (s.id, w)))
    }

    pub fn check_can_create(&self) -> Result<()> {
        if self.list.len() >= MAX_SESSIONS {
            return Err(LayoutError::Limit(format!(
                "a server holds at most {MAX_SESSIONS} sessions"
            )));
        }
        Ok(())
    }

    pub fn create(&mut self, label: Option<&str>) -> Result<SessionId> {
        self.check_can_create()?;
        let label = clean_label(label)?;
        let picked_label = self.pick_label();
        let id = SessionId::new();
        self.list.push(Session {
            id,
            picked_label,
            label,
            windows: Vec::new(),
            active: None,
            revision: 0,
            windows_made: 0,
        });
        self.changes.push(Change::Created(id));
        Ok(id)
    }

    /// Removes the session; returns its blocks, for the host to close.
    pub fn destroy(&mut self, id: SessionId) -> Result<Vec<BlockId>> {
        let index = self
            .list
            .iter()
            .position(|s| s.id == id)
            .ok_or(LayoutError::SessionNotFound(id))?;
        let session = self.list.remove(index);
        self.changes.push(Change::Destroyed(id));
        Ok(session
            .windows
            .iter()
            .flat_map(|w| w.layout.leaves())
            .collect())
    }

    pub fn set_label(&mut self, id: SessionId, label: &str) -> Result<()> {
        let label = clean_label(Some(label))?;
        self.edit(id, |s| {
            s.label = label;
            Ok(())
        })
    }

    /// Checks a new window with `blocks` blocks would fit.
    pub fn check_new_window(&self, id: SessionId, blocks: usize) -> Result<()> {
        let session = self.get(id)?;
        if session.windows.len() >= MAX_WINDOWS {
            return Err(LayoutError::Limit(format!(
                "a session holds at most {MAX_WINDOWS} windows"
            )));
        }
        check_window_blocks(blocks)
    }

    pub fn add_window(
        &mut self,
        id: SessionId,
        label: Option<&str>,
        layout: Node,
        focus: bool,
    ) -> Result<WindowId> {
        self.check_new_window(id, layout.leaves().len())?;
        let label = clean_label(label)?;
        self.edit(id, |s| {
            s.windows_made += 1;
            let window = Window::new(layout, label, s.windows_made);
            let wid = window.id;
            s.windows.push(window);
            if focus || s.active.is_none() {
                s.active = Some(wid);
            }
            Ok(wid)
        })
    }

    /// The window and anchor a new split goes into, checked for room for `blocks` more.
    pub fn split_target(
        &self,
        id: SessionId,
        anchor: Option<&str>,
        window: Option<WindowId>,
        blocks: usize,
    ) -> Result<(WindowId, Anchor)> {
        let session = self.get(id)?;
        let (wid, anchor) = match (anchor, window) {
            (Some(_), Some(_)) => {
                return Err(LayoutError::BadRequest(
                    "send anchor or window, not both".into(),
                ));
            }
            (Some(text), None) => {
                let anchor = Anchor::parse(text)?;
                let found = session.windows.iter().find(|w| match anchor {
                    Anchor::Block(b) => w.layout.contains(b),
                    Anchor::Split(sp) => w.layout.contains_split(sp),
                });
                let w = found.ok_or_else(|| {
                    LayoutError::NotFound(format!("{text} is not in a window of the session"))
                })?;
                (w.id, anchor)
            }
            (None, window) => {
                let w = session.window(session.pick_window(window)?)?;
                (w.id, Anchor::Block(w.focused))
            }
        };
        let current = session.window(wid)?.layout.leaves().len();
        check_window_blocks(current + blocks)?;
        Ok((wid, anchor))
    }

    #[allow(clippy::too_many_arguments)]
    pub fn insert(
        &mut self,
        id: SessionId,
        window: WindowId,
        anchor: Anchor,
        new: Node,
        direction: SplitDirection,
        side: Side,
        ratio: f64,
        focus: bool,
    ) -> Result<()> {
        let first = new.first();
        self.edit(id, |s| {
            let w = s.window_mut(window)?;
            let mut new = Some(new);
            if !w.layout.insert(anchor, &mut new, direction, side, ratio) {
                return Err(LayoutError::NotFound(
                    "the anchor has left the window".into(),
                ));
            }
            if focus {
                w.focus(first);
                s.active = Some(window);
            }
            Ok(())
        })
    }

    /// Takes `block` out of whatever window holds it.
    pub fn remove_block(&mut self, block: BlockId) -> Option<Placement> {
        let index = self
            .list
            .iter()
            .position(|s| s.window_of(block).is_some())?;
        let placement = self.list[index].remove_block(block);
        let id = self.list[index].id;
        self.changed(id);
        placement
    }

    /// Puts a block back where `placement` says, as near as still possible: beside its
    /// neighbour, else in a new window of its session. False when the session is gone.
    pub fn restore(&mut self, block: BlockId, placement: &Placement) -> bool {
        if let Some((neighbour, direction, side, ratio)) = placement.neighbour
            && let Ok(session) = self.get(placement.session)
            && let Some(wid) = session.window_of(neighbour)
            && session
                .window(wid)
                .is_ok_and(|w| w.layout.leaves().len() < MAX_WINDOW_BLOCKS)
        {
            return self
                .insert(
                    placement.session,
                    wid,
                    Anchor::Block(neighbour),
                    Node::Leaf(block),
                    direction,
                    side,
                    ratio,
                    true,
                )
                .is_ok();
        }
        self.add_window(placement.session, None, Node::Leaf(block), true)
            .is_ok()
    }

    /// Closes a window; returns its blocks, for the host to close.
    pub fn close_window(
        &mut self,
        id: SessionId,
        window: Option<WindowId>,
    ) -> Result<Vec<BlockId>> {
        self.edit(id, |s| {
            let wid = s.pick_window(window)?;
            let w = s
                .drop_window(wid)
                .ok_or_else(|| LayoutError::NotFound(format!("no window {wid} in the session")))?;
            Ok(w.layout.leaves())
        })
    }

    pub fn set_window_label(&mut self, id: SessionId, window: WindowId, label: &str) -> Result<()> {
        let label = clean_label(Some(label))?;
        self.edit(id, |s| {
            s.window_mut(window)?.label = label;
            Ok(())
        })
    }

    pub fn move_window(
        &mut self,
        id: SessionId,
        window: WindowId,
        before: Option<WindowId>,
    ) -> Result<()> {
        if before == Some(window) {
            return Err(LayoutError::BadRequest(
                "a window cannot go before itself".into(),
            ));
        }
        self.edit(id, |s| {
            s.window(window)?;
            if let Some(b) = before {
                s.window(b)?;
            }
            let index = s.windows.iter().position(|w| w.id == window).unwrap_or(0);
            let w = s.windows.remove(index);
            let to = match before {
                Some(b) => s.windows.iter().position(|w| w.id == b).unwrap_or(0),
                None => s.windows.len(),
            };
            s.windows.insert(to, w);
            Ok(())
        })
    }

    pub fn focus_window(&mut self, id: SessionId, window: WindowId) -> Result<()> {
        self.edit(id, |s| {
            s.window(window)?;
            s.active = Some(window);
            Ok(())
        })
    }

    pub fn focus_block(&mut self, id: SessionId, block: BlockId) -> Result<()> {
        self.edit(id, |s| {
            let wid = s.placed(block)?;
            s.window_mut(wid)?.focus(block);
            s.active = Some(wid);
            Ok(())
        })
    }

    /// The next (`step` 1) or previous (-1) block of the active window in layout order.
    pub fn focus_pane(&mut self, id: SessionId, step: isize, wrap: bool) -> Result<()> {
        self.edit(id, |s| {
            let wid = s.pick_window(None)?;
            let w = s.window_mut(wid)?;
            let leaves = w.layout.leaves();
            let at = leaves.iter().position(|b| *b == w.focused).unwrap_or(0) as isize;
            if let Some(next) = step_index(at, step, leaves.len(), wrap) {
                w.focus(leaves[next]);
            }
            Ok(())
        })
    }

    /// The next (`step` 1) or previous (-1) window.
    pub fn focus_window_step(&mut self, id: SessionId, step: isize, wrap: bool) -> Result<()> {
        self.edit(id, |s| {
            let wid = s.pick_window(None)?;
            let at = s.windows.iter().position(|w| w.id == wid).unwrap_or(0) as isize;
            if let Some(next) = step_index(at, step, s.windows.len(), wrap) {
                s.active = Some(s.windows[next].id);
            }
            Ok(())
        })
    }

    /// Focus on the nearest block in `direction` from the active window's focused block.
    pub fn focus_direction(
        &mut self,
        id: SessionId,
        direction: FocusDirection,
        wrap: bool,
    ) -> Result<()> {
        self.edit(id, |s| {
            let wid = s.pick_window(None)?;
            let w = s.window_mut(wid)?;
            let mut rects = Vec::new();
            w.layout.rects(Rect::FULL, &mut rects);
            if let Some(next) = nearest(&rects, w.focused, direction, wrap) {
                w.focus(next);
            }
            Ok(())
        })
    }

    /// Zooms (or unzooms, or switches) `block`, else the focused block of `window` or of the
    /// active window. Naming a block focuses it and activates its window.
    pub fn zoom(
        &mut self,
        id: SessionId,
        block: Option<BlockId>,
        window: Option<WindowId>,
        zoom: Option<bool>,
    ) -> Result<()> {
        if block.is_some() && window.is_some() {
            return Err(LayoutError::BadRequest(
                "send block or window, not both".into(),
            ));
        }
        self.edit(id, |s| {
            let (wid, target) = match block {
                Some(b) => {
                    let wid = s.placed(b)?;
                    s.window_mut(wid)?.focus(b);
                    s.active = Some(wid);
                    (wid, b)
                }
                None => {
                    let wid = s.pick_window(window)?;
                    (wid, s.window(wid)?.focused)
                }
            };
            let w = s.window_mut(wid)?;
            let on = zoom.unwrap_or(w.zoomed != Some(target));
            w.zoomed = on.then_some(target);
            Ok(())
        })
    }

    pub fn resize(
        &mut self,
        id: SessionId,
        direction: SplitDirection,
        before: BlockId,
        after: BlockId,
        ratio: f64,
    ) -> Result<()> {
        if before == after {
            return Err(LayoutError::BadRequest("name two different blocks".into()));
        }
        let ratio = check_ratio(Some(ratio))?;
        self.edit(id, |s| {
            let wa = s.placed(before)?;
            let wb = s.placed(after)?;
            if wa != wb {
                return Err(LayoutError::BadRequest(
                    "the blocks are in different windows".into(),
                ));
            }
            if !s
                .window_mut(wa)?
                .layout
                .resize(direction, before, after, ratio)
            {
                return Err(LayoutError::BadRequest(
                    "no split in that direction lies between the blocks".into(),
                ));
            }
            Ok(())
        })
    }

    /// Gives `window`'s (else the active window's) panes equal shares; with
    /// `keep_resized`, dragged dividers stay put.
    pub fn balance(
        &mut self,
        id: SessionId,
        window: Option<WindowId>,
        keep_resized: bool,
    ) -> Result<()> {
        self.edit(id, |s| {
            let wid = s.pick_window(window)?;
            s.window_mut(wid)?.layout.balance(keep_resized);
            Ok(())
        })
    }

    /// Exchanges two blocks' places. Focus follows a focused block of the active window.
    pub fn swap(&mut self, id: SessionId, a: BlockId, b: BlockId) -> Result<()> {
        if a == b {
            return Err(LayoutError::BadRequest("name two different blocks".into()));
        }
        self.edit(id, |s| {
            let wa = s.placed(a)?;
            let wb = s.placed(b)?;
            let marker = placeholder();
            s.window_mut(wa)?.layout.replace(a, marker);
            s.window_mut(wb)?.layout.replace(b, a);
            s.window_mut(wa)?.layout.replace(marker, b);
            if wa != wb {
                let active = s.active;
                let mut follow = None;
                for (from, to, moved, other) in [(wa, wb, a, b), (wb, wa, b, a)] {
                    let w = s.window_mut(from)?;
                    if w.focused == moved {
                        w.focused = other;
                        if active == Some(from) {
                            follow = Some((to, moved));
                        }
                    }
                    if w.zoomed == Some(moved) {
                        w.zoomed = None;
                    }
                }
                if let Some((to, moved)) = follow {
                    s.window_mut(to)?.focus(moved);
                    s.active = Some(to);
                }
            }
            Ok(())
        })
    }

    /// Places `block` (in any window of any session, or detached) beside `anchor`, a block
    /// in a window of session `id`.
    pub fn move_block(
        &mut self,
        id: SessionId,
        block: BlockId,
        anchor: BlockId,
        direction: SplitDirection,
        side: Side,
        ratio: Option<f64>,
    ) -> Result<()> {
        if block == anchor {
            return Err(LayoutError::BadRequest(
                "a block cannot go beside itself".into(),
            ));
        }
        let ratio = check_ratio(ratio)?;
        let target = self.get(id)?.placed(anchor)?;
        let source = self.locate(block);
        if source.map(|(_, w)| w) != Some(target) {
            let count = self.get(id)?.window(target)?.layout.leaves().len();
            check_window_blocks(count + 1)?;
        }
        let had_focus = source.is_some_and(|(sid, wid)| {
            self.get(sid)
                .and_then(|s| s.window(wid))
                .is_ok_and(|w| w.focused == block)
        });
        if let Some((sid, _)) = source {
            self.list
                .iter_mut()
                .find(|s| s.id == sid)
                .and_then(|s| s.remove_block(block));
            if sid != id {
                self.changed(sid);
            }
        }
        self.edit(id, |s| {
            // The source window may have closed, but the anchor's window holds the anchor.
            let w = s.window_mut(target)?;
            let mut new = Some(Node::Leaf(block));
            w.layout
                .insert(Anchor::Block(anchor), &mut new, direction, side, ratio);
            if had_focus {
                w.focus(block);
                s.active = Some(target);
            }
            Ok(())
        })
    }

    /// Takes `block` out of its window of session `id`; it keeps running, detached.
    /// Detaching a block that is in no window of the session changes nothing.
    pub fn detach(&mut self, id: SessionId, block: BlockId) -> Result<()> {
        if self.get(id)?.window_of(block).is_none() {
            return Ok(());
        }
        self.edit(id, |s| {
            s.remove_block(block);
            Ok(())
        })
    }

    /// Two words, such as `amber-harbor`, that no session has as its label.
    fn pick_label(&self) -> String {
        const FIRST: &[&str] = &[
            "amber", "brisk", "cedar", "dusky", "early", "fallow", "gentle", "hollow", "ivory",
            "jolly", "kindred", "lucid", "mellow", "nimble", "olive", "placid", "rapid", "silver",
            "tidal", "upland", "vivid", "woven", "young", "zesty",
        ];
        const SECOND: &[&str] = &[
            "anchor", "bridge", "canyon", "delta", "ember", "fjord", "grove", "harbor", "island",
            "jetty", "kestrel", "lagoon", "mesa", "orchard", "pier", "quarry", "ridge", "summit",
            "tundra", "valley", "willow", "yard",
        ];
        let seed = SessionId::new().uuid().as_u128();
        for attempt in 0..(FIRST.len() * SECOND.len()) as u128 {
            let n = seed.wrapping_add(attempt.wrapping_mul(7919));
            let label = format!(
                "{}-{}",
                FIRST[(n % FIRST.len() as u128) as usize],
                SECOND[((n >> 16) % SECOND.len() as u128) as usize]
            );
            if !self.list.iter().any(|s| s.label() == label) {
                return label;
            }
        }
        format!("session-{}", self.list.len() + 1)
    }
}

fn check_window_blocks(count: usize) -> Result<()> {
    if count > MAX_WINDOW_BLOCKS {
        return Err(LayoutError::Limit(format!(
            "a window holds at most {MAX_WINDOW_BLOCKS} blocks"
        )));
    }
    Ok(())
}

/// Trimmed; None when empty. Errors on control characters and length.
fn clean_label(label: Option<&str>) -> Result<Option<String>> {
    let Some(label) = label.map(str::trim).filter(|l| !l.is_empty()) else {
        return Ok(None);
    };
    if label.chars().any(char::is_control) {
        return Err(LayoutError::BadRequest(
            "labels cannot hold control characters".into(),
        ));
    }
    if label.chars().count() > LABEL_MAX {
        return Err(LayoutError::BadRequest(format!(
            "labels hold at most {LABEL_MAX} characters"
        )));
    }
    Ok(Some(label.to_owned()))
}

fn step_index(at: isize, step: isize, len: usize, wrap: bool) -> Option<usize> {
    let len = len as isize;
    let next = at + step;
    if (0..len).contains(&next) {
        Some(next as usize)
    } else if wrap && len > 0 {
        Some(next.rem_euclid(len) as usize)
    } else {
        None
    }
}

/// The block nearest `from` in `direction`: the smallest gap, then one that overlaps it
/// across, then the nearest center across. With `wrap`, the farthest block on the other
/// side that overlaps it across when none lies that way.
fn nearest(
    rects: &[(BlockId, Rect)],
    from: BlockId,
    direction: FocusDirection,
    wrap: bool,
) -> Option<BlockId> {
    let (_, c) = *rects.iter().find(|(b, _)| *b == from)?;
    let horizontal = matches!(direction, FocusDirection::Left | FocusDirection::Right);
    let across = |r: &Rect| -> (f64, f64) {
        if horizontal {
            (r.y, r.y + r.height)
        } else {
            (r.x, r.x + r.width)
        }
    };
    let (c0, c1) = across(&c);
    let overlaps = |r: &Rect| {
        let (r0, r1) = across(r);
        r0 < c1 - EPSILON && r1 > c0 + EPSILON
    };
    let center_gap = |r: &Rect| {
        let (r0, r1) = across(r);
        ((r0 + r1) / 2.0 - (c0 + c1) / 2.0).abs()
    };
    let gap = |r: &Rect| -> Option<f64> {
        let g = match direction {
            FocusDirection::Left => c.x - (r.x + r.width),
            FocusDirection::Right => r.x - (c.x + c.width),
            FocusDirection::Up => c.y - (r.y + r.height),
            FocusDirection::Down => r.y - (c.y + c.height),
        };
        (g > -EPSILON).then_some(g.max(0.0))
    };
    let others = rects.iter().filter(|(b, _)| *b != from);
    let best = others
        .clone()
        .filter_map(|(b, r)| gap(r).map(|g| (*b, g, !overlaps(r), center_gap(r))))
        .min_by(|x, y| {
            (x.1, x.2, x.3)
                .partial_cmp(&(y.1, y.2, y.3))
                .unwrap_or(std::cmp::Ordering::Equal)
        })
        .map(|(b, ..)| b);
    if best.is_some() || !wrap {
        return best;
    }
    // Wrap: from the opposite edge, the first block met.
    let far = |r: &Rect| match direction {
        FocusDirection::Left => -(r.x + r.width),
        FocusDirection::Right => r.x,
        FocusDirection::Up => -(r.y + r.height),
        FocusDirection::Down => r.y,
    };
    others
        .filter(|(_, r)| overlaps(r))
        .min_by(|(_, x), (_, y)| {
            far(x)
                .partial_cmp(&far(y))
                .unwrap_or(std::cmp::Ordering::Equal)
        })
        .map(|(b, _)| *b)
}

#[cfg(test)]
mod tests {
    use super::*;
    use SplitDirection::{Horizontal, Vertical};

    fn blocks(n: usize) -> Vec<BlockId> {
        (0..n).map(|_| BlockId::new()).collect()
    }

    /// A session with one window: `a | (b / c)`.
    fn three() -> (Sessions, SessionId, WindowId, [BlockId; 3]) {
        let b = blocks(3);
        let mut s = Sessions::default();
        let id = s.create(Some("work")).unwrap();
        let layout = Node::split(
            Horizontal,
            0.5,
            Node::Leaf(b[0]),
            Node::split(Vertical, 0.5, Node::Leaf(b[1]), Node::Leaf(b[2])),
        );
        let w = s.add_window(id, None, layout, true).unwrap();
        (s, id, w, [b[0], b[1], b[2]])
    }

    fn window(s: &Sessions, id: SessionId) -> WindowView {
        s.view(id).unwrap().windows[0].clone()
    }

    #[test]
    fn restored_sessions_drop_blocks_that_did_not_start() {
        let (mut s, id, w, [a, b, c]) = three();
        s.focus_block(id, b).unwrap();
        s.zoom(id, Some(b), None, Some(true)).unwrap();
        let saved = s.saved();
        let mut restored = Sessions::default();
        restored.restore_saved(saved, |block| block != b);
        assert_eq!(restored.take_changes(), vec![Change::Created(id)]);
        let view = restored.view(id).unwrap();
        assert_eq!(view.label, "work");
        assert_eq!(view.active_window, Some(w));
        let window = &view.windows[0];
        assert_eq!((window.focused_block, window.zoomed_block), (a, None));
        assert_eq!(
            restored.get(id).unwrap().windows[0].layout.leaves(),
            vec![a, c]
        );
        // Nothing alive: the window goes, the session stays.
        let mut empty = Sessions::default();
        empty.restore_saved(s.saved(), |_| false);
        assert!(empty.view(id).unwrap().windows.is_empty());
    }

    #[test]
    fn views_carry_rects_and_revisions() {
        let (s, id, w, [a, b, c]) = three();
        let view = s.view(id).unwrap();
        assert_eq!(view.label, "work");
        assert_eq!(view.revision, 1);
        assert_eq!(view.active_window, Some(w));
        let mut rects = Vec::new();
        s.get(id).unwrap().windows[0]
            .layout
            .rects(Rect::FULL, &mut rects);
        assert_eq!(
            rects[0],
            (
                a,
                Rect {
                    x: 0.0,
                    y: 0.0,
                    width: 0.5,
                    height: 1.0
                }
            )
        );
        assert_eq!(
            rects[1],
            (
                b,
                Rect {
                    x: 0.5,
                    y: 0.0,
                    width: 0.5,
                    height: 0.5
                }
            )
        );
        assert_eq!(
            rects[2],
            (
                c,
                Rect {
                    x: 0.5,
                    y: 0.5,
                    width: 0.5,
                    height: 0.5
                }
            )
        );
        assert_eq!(view.windows[0].focused_block, a);
    }

    #[test]
    fn removing_a_block_gives_its_space_to_its_neighbour() {
        let (mut s, id, _, [a, b, c]) = three();
        s.focus_block(id, b).unwrap();
        let placement = s.remove_block(b).unwrap();
        assert_eq!(placement.neighbour, Some((c, Vertical, Side::Before, 0.5)));
        let w = window(&s, id);
        assert_eq!(w.focused_block, c, "focus passes to the neighbour");
        assert_eq!(s.get(id).unwrap().windows[0].layout.leaves(), vec![a, c]);
        // Undo puts it back above c.
        assert!(s.restore(b, &placement));
        assert_eq!(s.get(id).unwrap().windows[0].layout.leaves(), vec![a, b, c]);
        // The last blocks leave: the window closes.
        s.remove_block(a);
        s.remove_block(b);
        s.remove_block(c);
        assert!(s.view(id).unwrap().windows.is_empty());
        assert_eq!(s.view(id).unwrap().active_window, None);
    }

    #[test]
    fn splits_go_beside_blocks_or_splits() {
        let (mut s, id, w, [a, b, c]) = three();
        let new = blocks(2);
        let (wid, anchor) = s.split_target(id, None, None, 1).unwrap();
        assert_eq!((wid, anchor), (w, Anchor::Block(a)));
        s.insert(
            id,
            w,
            anchor,
            Node::Leaf(new[0]),
            Vertical,
            Side::After,
            0.5,
            true,
        )
        .unwrap();
        assert_eq!(
            s.get(id).unwrap().windows[0].layout.leaves(),
            vec![a, new[0], b, c]
        );
        assert_eq!(window(&s, id).focused_block, new[0]);
        // Beside the right split: the new block spans the right half's height.
        let right = match &s.get(id).unwrap().windows[0].layout {
            Node::Split(sp) => match &sp.after {
                Node::Split(r) => r.id,
                Node::Leaf(_) => unreachable!(),
            },
            Node::Leaf(_) => unreachable!(),
        };
        let (_, anchor) = s
            .split_target(id, Some(&right.to_string()), None, 1)
            .unwrap();
        s.insert(
            id,
            w,
            anchor,
            Node::Leaf(new[1]),
            Horizontal,
            Side::After,
            0.5,
            false,
        )
        .unwrap();
        assert_eq!(
            s.get(id).unwrap().windows[0].layout.leaves(),
            vec![a, new[0], b, c, new[1]]
        );
        assert_eq!(window(&s, id).focused_block, new[0], "no focus asked");
        assert!(matches!(
            s.split_target(id, Some("nonsense"), None, 1),
            Err(LayoutError::BadRequest(_))
        ));
        assert!(matches!(
            s.split_target(id, None, None, MAX_WINDOW_BLOCKS),
            Err(LayoutError::Limit(_))
        ));
    }

    #[test]
    fn focus_moves_by_direction_and_order() {
        let (mut s, id, _, [a, b, c]) = three();
        s.focus_direction(id, FocusDirection::Right, false).unwrap();
        assert_eq!(
            window(&s, id).focused_block,
            b,
            "upper of the two on the right"
        );
        s.focus_direction(id, FocusDirection::Down, false).unwrap();
        assert_eq!(window(&s, id).focused_block, c);
        s.focus_direction(id, FocusDirection::Down, false).unwrap();
        assert_eq!(window(&s, id).focused_block, c, "nothing below, no wrap");
        s.focus_direction(id, FocusDirection::Down, true).unwrap();
        assert_eq!(window(&s, id).focused_block, b, "wraps to the top");
        s.focus_direction(id, FocusDirection::Left, false).unwrap();
        assert_eq!(window(&s, id).focused_block, a);
        s.focus_pane(id, -1, false).unwrap();
        assert_eq!(window(&s, id).focused_block, a);
        s.focus_pane(id, -1, true).unwrap();
        assert_eq!(window(&s, id).focused_block, c);
    }

    #[test]
    fn zoom_follows_focus() {
        let (mut s, id, _, [a, b, _]) = three();
        s.zoom(id, Some(b), None, None).unwrap();
        let w = window(&s, id);
        assert_eq!((w.focused_block, w.zoomed_block), (b, Some(b)));
        s.zoom(id, None, None, None).unwrap();
        assert_eq!(window(&s, id).zoomed_block, None, "switches off");
        s.zoom(id, None, None, Some(true)).unwrap();
        s.focus_block(id, a).unwrap();
        assert_eq!(window(&s, id).zoomed_block, None, "focus elsewhere ends it");
    }

    #[test]
    fn resize_finds_the_innermost_split() {
        let (mut s, id, _, [a, b, c]) = three();
        s.resize(id, Vertical, b, c, 0.3).unwrap();
        s.resize(id, Horizontal, a, c, 0.7).unwrap();
        let layout = window(&s, id).layout;
        let top = layout.split.unwrap();
        assert_eq!(top.ratio, 0.7);
        assert_eq!(top.after.split.unwrap().ratio, 0.3);
        assert!(matches!(
            s.resize(id, Vertical, a, b, 0.5),
            Err(LayoutError::BadRequest(_))
        ));
        assert!(matches!(
            s.resize(id, Vertical, b, c, 1.0),
            Err(LayoutError::BadRequest(_))
        ));
    }

    #[test]
    fn balance_gives_side_by_side_panes_equal_shares() {
        let (mut s, id, _, [b, c, d]) = three();
        s.resize(id, Vertical, c, d, 0.2).unwrap();
        s.balance(id, None, false).unwrap();
        let top = window(&s, id).layout.split.unwrap();
        assert_eq!(top.ratio, 0.5);
        assert_eq!(top.after.split.unwrap().ratio, 0.5);
        let _ = b;

        let a = BlockId::new();
        let mut row = Node::split(
            Horizontal,
            0.5,
            Node::Leaf(a),
            Node::split(Horizontal, 0.5, Node::Leaf(c), Node::Leaf(d)),
        );
        row.balance(false);
        let Node::Split(top) = &row else { panic!() };
        assert!((top.ratio - 1.0 / 3.0).abs() < 1e-9);
    }

    #[test]
    fn balance_can_keep_dragged_dividers() {
        let (mut s, id, _, [_, c, d]) = three();
        s.resize(id, Vertical, c, d, 0.2).unwrap();
        s.balance(id, None, true).unwrap();
        let inner = |s: &Sessions| {
            window(s, id)
                .layout
                .split
                .unwrap()
                .after
                .split
                .unwrap()
                .ratio
        };
        assert_eq!(inner(&s), 0.2);
        // A full balance evens it out and forgets the drag.
        s.balance(id, None, false).unwrap();
        assert_eq!(inner(&s), 0.5);
        let mut layout = s.get(id).unwrap().windows[0].layout.clone();
        layout.balance(true);
        let Node::Split(top) = &layout else { panic!() };
        let Node::Split(after) = &top.after else {
            panic!()
        };
        assert!(!after.resized);
    }

    #[test]
    fn swaps_and_moves_carry_focus() {
        let (mut s, id, w1, [a, b, c]) = three();
        let d = BlockId::new();
        let w2 = s
            .add_window(id, Some("logs"), Node::Leaf(d), false)
            .unwrap();
        // a is focused in the active window; it swaps into the other window.
        s.swap(id, a, d).unwrap();
        let view = s.view(id).unwrap();
        assert_eq!(view.active_window, Some(w2));
        assert_eq!(view.windows[1].focused_block, a);
        assert_eq!(view.windows[0].focused_block, d);
        assert_eq!(s.get(id).unwrap().windows[0].layout.leaves(), vec![d, b, c]);
        // a moves back beside c, below it; its old window empties and closes.
        s.move_block(id, a, c, Vertical, Side::After, None).unwrap();
        let view = s.view(id).unwrap();
        assert_eq!(view.windows.len(), 1);
        assert_eq!(view.active_window, Some(w1));
        assert_eq!(view.windows[0].focused_block, a);
        assert_eq!(
            s.get(id).unwrap().windows[0].layout.leaves(),
            vec![d, b, c, a]
        );
        // A detached block can be placed too, without taking focus.
        let e = BlockId::new();
        s.move_block(id, e, d, Horizontal, Side::Before, Some(0.25))
            .unwrap();
        assert_eq!(window(&s, id).focused_block, a);
        s.detach(id, e).unwrap();
        assert_eq!(s.locate(e), None);
        assert_eq!(s.locate(d), Some((id, w1)));
    }

    #[test]
    fn windows_close_move_and_step() {
        let (mut s, id, w1, _) = three();
        let w2 = s
            .add_window(id, None, Node::Leaf(BlockId::new()), true)
            .unwrap();
        let w3 = s
            .add_window(id, None, Node::Leaf(BlockId::new()), true)
            .unwrap();
        s.move_window(id, w3, Some(w1)).unwrap();
        let order: Vec<_> = s.view(id).unwrap().windows.iter().map(|w| w.id).collect();
        assert_eq!(order, vec![w3, w1, w2]);
        s.focus_window_step(id, 1, false).unwrap();
        assert_eq!(s.view(id).unwrap().active_window, Some(w1));
        let closed = s.close_window(id, None).unwrap();
        assert_eq!(closed.len(), 3);
        assert_eq!(
            s.view(id).unwrap().active_window,
            Some(w2),
            "the one after it"
        );
        assert_eq!(s.view(id).unwrap().windows[1].label, "Window 2");
        let blocks = s.destroy(id).unwrap();
        assert_eq!(blocks.len(), 2);
        let changes = s.take_changes();
        assert_eq!(changes.first(), Some(&Change::Created(id)));
        assert_eq!(changes.last(), Some(&Change::Destroyed(id)));
    }

    #[test]
    fn labels_are_checked_and_picked() {
        let mut s = Sessions::default();
        let a = s.create(None).unwrap();
        let b = s.create(Some("  ")).unwrap();
        let (la, lb) = (s.view(a).unwrap().label, s.view(b).unwrap().label);
        assert!(la.contains('-') && la != lb);
        assert!(matches!(
            s.set_label(a, "bad\u{7}"),
            Err(LayoutError::BadRequest(_))
        ));
        s.set_label(a, "mine").unwrap();
        assert_eq!(s.view(a).unwrap().label, "mine");
        s.set_label(a, "").unwrap();
        assert_eq!(s.view(a).unwrap().label, la, "back to the picked label");
    }
}
