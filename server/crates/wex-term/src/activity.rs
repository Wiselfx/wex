//! Program status records (OSC 7501) and progress (OSC 9;4), reduced to one [`Activity`]
//! per block.
//!
//! Records follow the protocol's rules: one per id, a report replaces its record, a clear
//! removes the id and everything beneath it, a record without an app inherits its nearest
//! ancestor's, a new shell prompt or a reset removes working and blocked records. The block
//! shows the root record when there is one, otherwise the record that most needs the user.

use std::collections::BTreeMap;

use wex_protocol::control::{Activity, ActivityNeed, ActivityState};

/// Records kept per block; the least recently updated goes first past this.
const MAX_RECORDS: usize = 64;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Report {
    /// `None`: clear.
    pub state: Option<ActivityState>,
    pub need: Option<ActivityNeed>,
    pub progress: Option<u8>,
    pub id: String,
    pub app: String,
    pub message: String,
}

#[derive(Debug, Clone)]
struct Record {
    report: Report,
    updated: u64,
}

/// OSC 9;4 state.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Progress {
    #[default]
    None,
    Set(u8),
    Busy,
    Failed(Option<u8>),
    Paused(Option<u8>),
}

#[derive(Debug, Default)]
pub struct Records {
    records: BTreeMap<String, Record>,
    progress: Progress,
    clock: u64,
}

impl Records {
    pub fn report(&mut self, report: Report) {
        self.clock += 1;
        let Some(_) = report.state else {
            let id = report.id;
            self.records.retain(|key, _| {
                !(id.is_empty() || key == &id || key.starts_with(&format!("{id}/")))
            });
            return;
        };
        if !self.records.contains_key(&report.id)
            && self.records.len() >= MAX_RECORDS
            && let Some(oldest) = self
                .records
                .iter()
                .min_by_key(|(_, r)| r.updated)
                .map(|(k, _)| k.clone())
        {
            self.records.remove(&oldest);
        }
        self.records.insert(
            report.id.clone(),
            Record {
                report,
                updated: self.clock,
            },
        );
    }

    pub fn set_progress(&mut self, progress: Progress) {
        self.progress = progress;
    }

    /// A new shell prompt: the program that was working or blocked is gone.
    pub fn prompt_started(&mut self) {
        self.records.retain(|_, r| {
            !matches!(
                r.report.state,
                Some(ActivityState::Working | ActivityState::Blocked)
            )
        });
        self.progress = Progress::None;
    }

    pub fn reset(&mut self) {
        self.records.clear();
        self.progress = Progress::None;
    }

    pub fn activity(&self) -> Activity {
        let shown = self.records.get("").or_else(|| {
            self.records
                .values()
                .max_by_key(|r| (urgency(r.report.state), r.updated))
        });
        let mut activity = Activity::default();
        if let Some(record) = shown {
            let r = &record.report;
            activity.state = r.state;
            activity.need = r.need;
            activity.app = self.app(&r.id);
            activity.message = r.message.clone();
            activity.progress = r.progress;
        }
        match self.progress {
            Progress::None => {}
            Progress::Set(p) => activity.progress = activity.progress.or(Some(p)),
            Progress::Busy => activity.busy = true,
            Progress::Failed(p) | Progress::Paused(p) => {
                activity.progress = activity.progress.or(p);
                activity.failed = matches!(self.progress, Progress::Failed(_));
            }
        }
        activity
    }

    /// The record's app, or its nearest ancestor's.
    fn app(&self, id: &str) -> String {
        let mut id = id;
        loop {
            if let Some(r) = self.records.get(id)
                && !r.report.app.is_empty()
            {
                return r.report.app.clone();
            }
            if id.is_empty() {
                return String::new();
            }
            id = id.rfind('/').map_or("", |i| &id[..i]);
        }
    }
}

fn urgency(state: Option<ActivityState>) -> u8 {
    match state {
        Some(ActivityState::Blocked) => 5,
        Some(ActivityState::Error) => 4,
        Some(ActivityState::Done) => 3,
        Some(ActivityState::Working) => 2,
        Some(ActivityState::Idle) => 1,
        None => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn report(id: &str, state: ActivityState, app: &str) -> Report {
        Report {
            state: Some(state),
            need: None,
            progress: None,
            id: id.into(),
            app: app.into(),
            message: String::new(),
        }
    }

    #[test]
    fn root_record_wins() {
        let mut r = Records::default();
        r.report(report("build", ActivityState::Blocked, "make"));
        assert_eq!(r.activity().state, Some(ActivityState::Blocked));
        r.report(report("", ActivityState::Working, "cargo"));
        assert_eq!(r.activity().state, Some(ActivityState::Working));
        assert_eq!(r.activity().app, "cargo");
    }

    #[test]
    fn children_inherit_app_and_clear_removes_subtrees() {
        let mut r = Records::default();
        r.report(report("deploy", ActivityState::Working, "terraform"));
        r.report(report("deploy/us", ActivityState::Blocked, ""));
        assert_eq!(r.activity().app, "terraform");
        assert_eq!(r.activity().state, Some(ActivityState::Blocked));
        r.report(Report {
            state: None,
            ..report("deploy", ActivityState::Idle, "")
        });
        assert!(r.activity().is_empty());
    }

    #[test]
    fn prompt_removes_running_work_and_keeps_results() {
        let mut r = Records::default();
        r.report(report("a", ActivityState::Working, "x"));
        r.report(report("b", ActivityState::Done, "y"));
        r.set_progress(Progress::Busy);
        r.prompt_started();
        let a = r.activity();
        assert_eq!(a.state, Some(ActivityState::Done));
        assert!(!a.busy);
    }

    #[test]
    fn progress_fills_in() {
        let mut r = Records::default();
        r.set_progress(Progress::Set(40));
        assert_eq!(r.activity().progress, Some(40));
        r.set_progress(Progress::Failed(Some(40)));
        assert!(r.activity().failed);
    }

    #[test]
    fn keeps_a_bounded_number_of_records() {
        let mut r = Records::default();
        for i in 0..100 {
            r.report(report(&format!("r{i}"), ActivityState::Idle, ""));
        }
        assert_eq!(r.records.len(), MAX_RECORDS);
        assert!(r.records.contains_key("r99"));
        assert!(!r.records.contains_key("r0"));
    }
}
