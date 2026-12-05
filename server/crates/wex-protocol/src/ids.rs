//! Typed, time-ordered identifiers: `block:0193…` (UUIDv7).
//!
//! The prefix makes IDs self-describing in logs and stops a block ID from being passed
//! where another kind is expected. UUIDv7 sorts by creation time.

use std::{fmt, str::FromStr};

use serde::{Deserialize, Deserializer, Serialize, Serializer};
use uuid::Uuid;

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum IdError {
    #[error("expected an id starting with `{expected}:`")]
    WrongPrefix { expected: &'static str },
    #[error("invalid uuid in id")]
    BadUuid,
}

macro_rules! typed_id {
    ($(#[$doc:meta])* $name:ident, $prefix:literal) => {
        $(#[$doc])*
        #[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
        pub struct $name(Uuid);

        impl $name {
            pub const PREFIX: &'static str = $prefix;

            /// A new, time-ordered id.
            pub fn new() -> Self {
                Self(Uuid::now_v7())
            }

            pub fn from_uuid(uuid: Uuid) -> Self {
                Self(uuid)
            }

            pub fn uuid(&self) -> Uuid {
                self.0
            }
        }

        impl Default for $name {
            fn default() -> Self {
                Self::new()
            }
        }

        impl fmt::Display for $name {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                write!(f, "{}:{}", $prefix, self.0)
            }
        }

        impl fmt::Debug for $name {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                fmt::Display::fmt(self, f)
            }
        }

        impl FromStr for $name {
            type Err = IdError;

            fn from_str(s: &str) -> Result<Self, IdError> {
                let rest = s
                    .strip_prefix($prefix)
                    .and_then(|r| r.strip_prefix(':'))
                    .ok_or(IdError::WrongPrefix { expected: $prefix })?;
                Uuid::parse_str(rest).map(Self).map_err(|_| IdError::BadUuid)
            }
        }

        impl Serialize for $name {
            fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
                s.collect_str(self)
            }
        }

        impl<'de> Deserialize<'de> for $name {
            fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
                let s = <std::borrow::Cow<'de, str>>::deserialize(d)?;
                s.parse().map_err(serde::de::Error::custom)
            }
        }
    };
}

typed_id!(
    /// A terminal: one PTY, one program, one libghostty-vt instance.
    BlockId,
    "block"
);

typed_id!(
    /// A group of windows, such as one project's.
    SessionId,
    "session"
);

typed_id!(
    /// A tab in a session, holding a split layout of blocks.
    WindowId,
    "window"
);

typed_id!(
    /// A division of a window's space between two parts of its layout.
    SplitId,
    "split"
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_through_string_and_json() {
        let id = BlockId::new();
        let s = id.to_string();
        assert!(s.starts_with("block:"));
        assert_eq!(s.parse::<BlockId>().unwrap(), id);
        let json = serde_json::to_string(&id).unwrap();
        assert_eq!(serde_json::from_str::<BlockId>(&json).unwrap(), id);
    }

    #[test]
    fn rejects_wrong_prefix_and_bad_uuid() {
        let uuid = Uuid::now_v7();
        assert_eq!(
            format!("session:{uuid}").parse::<BlockId>(),
            Err(IdError::WrongPrefix { expected: "block" })
        );
        assert_eq!("block:nope".parse::<BlockId>(), Err(IdError::BadUuid));
    }

    #[test]
    fn ids_sort_by_creation() {
        let a = BlockId::new();
        let b = BlockId::new();
        assert!(a < b);
    }
}
