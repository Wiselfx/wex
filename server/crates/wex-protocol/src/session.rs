//! Sessions, windows and split layouts: the wire types of the `session.*` methods.
//!
//! A session holds windows in order, one of them active. A window holds a layout: a tree
//! whose leaves are blocks and whose inner nodes split their space in two. Each window has
//! a focused block and may have a zoomed one. Blocks outside every window are detached.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::ids::{BlockId, SessionId, SplitId, WindowId};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum SplitDirection {
    /// `before` on the left, `after` on the right.
    Horizontal,
    /// `before` on top, `after` below.
    Vertical,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Side {
    /// The left or top part.
    Before,
    /// The right or bottom part.
    #[default]
    After,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum FocusDirection {
    Left,
    Right,
    Up,
    Down,
}

/// Fractions of the window's width and height, from its top-left corner.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    pub const FULL: Rect = Rect {
        x: 0.0,
        y: 0.0,
        width: 1.0,
        height: 1.0,
    };
}

/// Blocks to create and how to arrange them: `{"block": {...}}` or `{"split": {...}}`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LayoutInput {
    Block(BlockSpec),
    Split(Box<SplitInput>),
}

/// A new block in a layout. Empty `command`: the login shell.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct BlockSpec {
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub command: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cwd: Option<String>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub env: BTreeMap<String, String>,
    /// The block's name (`BlockInfo.name`).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SplitInput {
    pub direction: SplitDirection,
    /// The `before` part's share, above 0 and below 1. Default 0.5.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ratio: Option<f64>,
    pub before: LayoutInput,
    pub after: LayoutInput,
}

/// One node of a window's layout as shown: a block, or a split of two nodes.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LayoutNode {
    pub rect: Rect,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub block: Option<BlockId>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub split: Option<Box<LayoutSplit>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LayoutSplit {
    pub id: SplitId,
    pub direction: SplitDirection,
    pub ratio: f64,
    pub before: LayoutNode,
    pub after: LayoutNode,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WindowView {
    pub id: WindowId,
    pub label: String,
    pub is_active: bool,
    /// Receives typing; every window has one.
    pub focused_block: BlockId,
    /// Fills the window while set; the layout is unchanged underneath.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zoomed_block: Option<BlockId>,
    pub layout: LayoutNode,
}

/// A session's structure. `revision` rises by one with every change; keep the view with
/// the highest.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SessionView {
    pub id: SessionId,
    pub label: String,
    pub revision: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub active_window: Option<WindowId>,
    pub windows: Vec<WindowView>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionSummary {
    pub id: SessionId,
    pub label: String,
    pub revision: u64,
    pub windows: u32,
    pub blocks: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionListResult {
    pub sessions: Vec<SessionSummary>,
}

// MARK: Parameters

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionRef {
    pub session: SessionId,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SessionCreate {
    /// Default: two words the server picks, such as `amber-harbor`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
    /// The first window's layout; absent: no windows.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub layout: Option<LayoutInput>,
    /// Size of each new block until a client resizes it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub size: Option<GridSize>,
    /// Retrying with the same key returns the first call's response instead of creating
    /// again (see `docs/protocol.md`, idempotency). At most 128 bytes.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub idempotency_key: Option<String>,
}

/// Columns and rows.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct GridSize {
    pub cols: u16,
    pub rows: u16,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionSetLabel {
    pub session: SessionId,
    /// Empty: the label the server picked.
    pub label: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NewWindow {
    pub session: SessionId,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
    pub layout: LayoutInput,
    /// Make it the active window. Default true.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub focus: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub size: Option<GridSize>,
    /// Retrying with the same key returns the first call's response instead of creating
    /// again (see `docs/protocol.md`, idempotency). At most 128 bytes.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub idempotency_key: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NewSplit {
    pub session: SessionId,
    /// The block or split whose space to divide. Absent: the focused block of `window`, or
    /// of the active window.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub anchor: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub window: Option<WindowId>,
    pub direction: SplitDirection,
    #[serde(default)]
    pub side: Side,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ratio: Option<f64>,
    pub layout: LayoutInput,
    /// Focus the first new block and make its window active. Default false.
    #[serde(default)]
    pub focus: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub size: Option<GridSize>,
    /// Retrying with the same key returns the first call's response instead of creating
    /// again (see `docs/protocol.md`, idempotency). At most 128 bytes.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub idempotency_key: Option<String>,
}

/// Blocks a `new_window` or `new_split` started, in layout order.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct NewBlocksResult {
    pub window: WindowId,
    pub blocks: Vec<BlockId>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WindowRef {
    pub session: SessionId,
    /// Absent: the active window.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub window: Option<WindowId>,
}

/// `session.balance_window`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BalanceWindow {
    pub session: SessionId,
    /// Absent: the active window.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub window: Option<WindowId>,
    /// Splits whose divider was dragged (`session.resize_pane`) keep their ratio.
    /// Absent or false: every split is evened out and counts as not dragged.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub keep_resized: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WindowSetLabel {
    pub session: SessionId,
    pub window: WindowId,
    /// Empty: a label from the window's ID.
    pub label: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MoveWindow {
    pub session: SessionId,
    pub window: WindowId,
    /// Absent: to the end.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub before_window: Option<WindowId>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionBlockRef {
    pub session: SessionId,
    pub block: BlockId,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FocusDirectionParams {
    pub session: SessionId,
    pub direction: FocusDirection,
    #[serde(default)]
    pub wrap: bool,
}

/// `session.focus_next_pane`, `focus_previous_pane`, `focus_next_window`,
/// `focus_previous_window`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FocusStep {
    pub session: SessionId,
    #[serde(default)]
    pub wrap: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ZoomBlock {
    pub session: SessionId,
    /// Focuses it and makes its window active. Absent: the focused block of `window`, or of
    /// the active window.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub block: Option<BlockId>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub window: Option<WindowId>,
    /// Absent: switch.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zoom: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ResizePane {
    pub session: SessionId,
    pub direction: SplitDirection,
    pub before_block: BlockId,
    pub after_block: BlockId,
    /// The `before` part's share of the innermost split between the two.
    pub ratio: f64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SwapBlocks {
    pub session: SessionId,
    pub block: BlockId,
    pub other_block: BlockId,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MoveBlock {
    pub session: SessionId,
    /// Placed in any window of any session, or detached.
    pub block: BlockId,
    /// Placed in a window of `session`.
    pub anchor: BlockId,
    #[serde(default = "horizontal")]
    pub direction: SplitDirection,
    #[serde(default)]
    pub side: Side,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ratio: Option<f64>,
}

fn horizontal() -> SplitDirection {
    SplitDirection::Horizontal
}
