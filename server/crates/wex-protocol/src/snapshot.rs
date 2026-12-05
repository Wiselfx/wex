//! Record framing for libghostty-vt snapshots, without libghostty.
//!
//! A snapshot is a 10-byte envelope (`"GHOSTSNP"`, `u16` version) followed by records, each
//! with a 10-byte header: `u16 tag`, `u32 payload_len`, `u32 crc32c`, then the payload.
//! Records come in a fixed order: terminal state and the active screen, then `READY`, then
//! history pages newest to oldest (with Kitty image pixels anywhere), then `FINISH`.
//!
//! The server uses [`chunk_ranges`] to send whole records per frame, head first. The client
//! uses [`RecordIndex`] to know when enough bytes have arrived to call libghostty's
//! blocking decoder without it running dry: decoding to `READY` needs the head, and each
//! incremental step needs its whole unit plus lookahead ([`RecordIndex::can_step`]).
//!
//! CRCs are left to libghostty, which verifies every record.

use std::ops::Range;

use thiserror::Error;

pub const MAGIC: &[u8; 8] = b"GHOSTSNP";
pub const ENVELOPE_LEN: usize = 10;
pub const HEADER_LEN: usize = 10;

/// Record tags (`src/terminal/snapshot/record.zig` in Ghostty).
pub mod tag {
    pub const TERMINAL: u16 = 1;
    pub const SCREEN: u16 = 2;
    pub const PAGE: u16 = 3;
    pub const HISTORY: u16 = 4;
    pub const READY: u16 = 5;
    pub const FINISH: u16 = 6;
    pub const CONTINUATION: u16 = 7;
    pub const KITTY_IMAGE_STORAGE: u16 = 8;
    pub const KITTY_IMAGE_PAYLOAD: u16 = 9;
    pub const KITTY_IMAGE_PAGE_PLACEMENTS: u16 = 10;
}

/// Records a decoder may need to read past a unit's end before returning from one step.
const LOOKAHEAD_RECORDS: usize = 2;

#[derive(Debug, Error, PartialEq, Eq)]
pub enum FramingError {
    #[error("not a ghostty snapshot (bad magic)")]
    BadMagic,
    #[error("snapshot is incomplete")]
    Incomplete,
    #[error("snapshot has no READY record")]
    NoReady,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Record {
    pub tag: u16,
    /// Offset of the record header within the snapshot.
    pub start: usize,
    /// Offset just past the payload.
    pub end: usize,
}

/// Incrementally indexes the complete records in a growing snapshot buffer.
///
/// The caller owns the bytes and passes the whole buffer received so far to [`extend`].
///
/// [`extend`]: RecordIndex::extend
#[derive(Debug, Default)]
pub struct RecordIndex {
    version: Option<u16>,
    scan: usize,
    records: Vec<Record>,
    ready_end: Option<usize>,
    finish_end: Option<usize>,
}

impl RecordIndex {
    pub fn new() -> Self {
        Self::default()
    }

    /// Index any records completed by bytes appended to `buf` since the last call.
    pub fn extend(&mut self, buf: &[u8]) -> Result<(), FramingError> {
        if self.version.is_none() {
            if buf.len() < ENVELOPE_LEN {
                return Ok(());
            }
            if &buf[..8] != MAGIC {
                return Err(FramingError::BadMagic);
            }
            self.version = Some(u16::from_le_bytes([buf[8], buf[9]]));
            self.scan = ENVELOPE_LEN;
        }
        while self.finish_end.is_none() && buf.len() >= self.scan + HEADER_LEN {
            let h = &buf[self.scan..self.scan + HEADER_LEN];
            let tag = u16::from_le_bytes([h[0], h[1]]);
            let len = u32::from_le_bytes([h[2], h[3], h[4], h[5]]) as usize;
            let end = self.scan + HEADER_LEN + len;
            if buf.len() < end {
                break;
            }
            self.records.push(Record {
                tag,
                start: self.scan,
                end,
            });
            match tag {
                tag::READY => self.ready_end = Some(end),
                tag::FINISH => self.finish_end = Some(end),
                _ => {}
            }
            self.scan = end;
        }
        Ok(())
    }

    /// Snapshot format version from the envelope, once received.
    pub fn version(&self) -> Option<u16> {
        self.version
    }

    pub fn records(&self) -> &[Record] {
        &self.records
    }

    /// End of the `READY` record: once this many bytes are buffered, decoding to READY
    /// cannot run dry.
    pub fn ready_end(&self) -> Option<usize> {
        self.ready_end
    }

    /// End of `FINISH`: the whole snapshot is buffered.
    pub fn finish_end(&self) -> Option<usize> {
        self.finish_end
    }

    /// Whether an incremental decoder whose source position is `position` can decode one
    /// more unit (a history page with its placements, one image's pixels, or FINISH)
    /// using only buffered bytes.
    pub fn can_step(&self, position: usize) -> bool {
        if self.finish_end.is_some() {
            return true;
        }
        let first = self.records.partition_point(|r| r.start < position);
        let unit_end = self.records[first..]
            .iter()
            .position(|r| matches!(r.tag, tag::PAGE | tag::KITTY_IMAGE_PAYLOAD | tag::FINISH));
        match unit_end {
            Some(i) => {
                let j = first + i;
                self.records[j].tag == tag::FINISH || self.records.len() > j + LOOKAHEAD_RECORDS
            }
            None => false,
        }
    }
}

/// Split a complete snapshot into record-aligned byte ranges for sending.
///
/// The first range ends exactly at the end of `READY` (the renderable head). Later ranges
/// hold whole records and are at least `target` bytes, except the last.
pub fn chunk_ranges(snapshot: &[u8], target: usize) -> Result<Vec<Range<usize>>, FramingError> {
    let mut index = RecordIndex::new();
    index.extend(snapshot)?;
    let finish = index.finish_end().ok_or(FramingError::Incomplete)?;
    let ready = index.ready_end().ok_or(FramingError::NoReady)?;
    let mut ranges = Vec::with_capacity(index.records().len() / 8 + 2);
    ranges.push(0..ready);
    let mut start = ready;
    for r in index.records().iter().filter(|r| r.start >= ready) {
        if r.end - start >= target || r.end == finish {
            ranges.push(start..r.end);
            start = r.end;
        }
    }
    Ok(ranges)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn record(tag: u16, payload: &[u8]) -> Vec<u8> {
        let mut v = tag.to_le_bytes().to_vec();
        v.extend_from_slice(&(payload.len() as u32).to_le_bytes());
        v.extend_from_slice(&[0; 4]);
        v.extend_from_slice(payload);
        v
    }

    fn fake_snapshot() -> Vec<u8> {
        let mut s = MAGIC.to_vec();
        s.extend_from_slice(&1u16.to_le_bytes());
        for (t, p) in [
            (tag::TERMINAL, &b"term"[..]),
            (tag::SCREEN, b"s"),
            (tag::PAGE, b"active"),
            (tag::CONTINUATION, b""),
            (tag::READY, b""),
            (tag::HISTORY, b"h"),
            (tag::PAGE, b"history page 1"),
            (tag::PAGE, b"history page 2"),
            (tag::KITTY_IMAGE_PAYLOAD, b"pixels"),
            (tag::PAGE, b"history page 3"),
            (tag::FINISH, b""),
        ] {
            s.extend(record(t, p));
        }
        s
    }

    #[test]
    fn indexes_records_as_bytes_arrive() {
        let snap = fake_snapshot();
        let mut idx = RecordIndex::new();
        for n in 0..=snap.len() {
            idx.extend(&snap[..n]).unwrap();
        }
        assert_eq!(idx.version(), Some(1));
        assert_eq!(idx.records().len(), 11);
        assert_eq!(idx.finish_end(), Some(snap.len()));
        assert_eq!(idx.records()[4].tag, tag::READY);
        assert_eq!(idx.ready_end(), Some(idx.records()[4].end));
    }

    #[test]
    fn rejects_non_snapshots() {
        assert_eq!(
            RecordIndex::new().extend(b"NOTASNAPSHOT"),
            Err(FramingError::BadMagic)
        );
    }

    #[test]
    fn can_step_requires_unit_plus_lookahead() {
        let snap = fake_snapshot();
        let mut idx = RecordIndex::new();
        let ready = {
            let mut full = RecordIndex::new();
            full.extend(&snap).unwrap();
            full.ready_end().unwrap()
        };
        let recs: Vec<Record> = {
            let mut full = RecordIndex::new();
            full.extend(&snap).unwrap();
            full.records().to_vec()
        };
        // Through HISTORY + first history PAGE only: no lookahead yet.
        idx.extend(&snap[..recs[6].end]).unwrap();
        assert!(!idx.can_step(ready));
        // Plus two more records: the first unit can be decoded.
        idx.extend(&snap[..recs[8].end]).unwrap();
        assert!(idx.can_step(ready));
        // Everything buffered: any step is safe.
        idx.extend(&snap).unwrap();
        assert!(idx.can_step(recs[9].start));
    }

    #[test]
    fn chunks_start_with_the_head_and_cover_everything() {
        let snap = fake_snapshot();
        let ranges = chunk_ranges(&snap, 20).unwrap();
        let mut idx = RecordIndex::new();
        idx.extend(&snap).unwrap();
        assert_eq!(ranges[0], 0..idx.ready_end().unwrap());
        assert_eq!(ranges.last().unwrap().end, snap.len());
        for w in ranges.windows(2) {
            assert_eq!(w[0].end, w[1].start);
        }
        let boundaries: Vec<usize> = idx.records().iter().map(|r| r.end).collect();
        assert!(ranges.iter().all(|r| boundaries.contains(&r.end)));
        assert_eq!(
            chunk_ranges(&snap[..snap.len() - 1], 20),
            Err(FramingError::Incomplete)
        );
    }
}
