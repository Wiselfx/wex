//! Data channel: binary WebSocket frames, one socket per attached block.
//!
//! Every frame is `[u8 kind][payload]`; integers are little-endian.
//!
//! The server's output stream has a byte **offset**: the number of PTY output bytes the block
//! has produced since it started. A snapshot is taken at an offset, and every later
//! [`ServerFrame::Output`] and [`ServerFrame::Size`] carries the offset it applies at, so a
//! client can check it saw an unbroken stream and ask for [`ClientFrame::Resync`] if not.
//!
//! Attach sequence:
//!
//! ```text
//! SnapshotBegin{offset} → SnapshotChunk… (head through READY first) → interleaved
//! Output/Size frames and further SnapshotChunk frames (history, newest first) → SnapshotEnd
//! ```
//!
//! A client can render and apply `Output` as soon as it has decoded the head; history pages
//! may still be arriving. Each `SnapshotChunk` decompresses to whole snapshot records.

use thiserror::Error;

/// Server → client frame kinds.
pub mod kind {
    pub const SNAPSHOT_BEGIN: u8 = 0x01;
    pub const SNAPSHOT_CHUNK: u8 = 0x02;
    pub const SNAPSHOT_END: u8 = 0x03;
    pub const OUTPUT: u8 = 0x04;
    pub const SIZE: u8 = 0x05;
    pub const EXITED: u8 = 0x06;

    /// Client → server frame kinds.
    pub const INPUT: u8 = 0x81;
    pub const RESIZE: u8 = 0x82;
    pub const RESYNC: u8 = 0x83;
}

/// How `SnapshotChunk` payloads are encoded.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Compression {
    None = 0,
    /// Raw DEFLATE (RFC 1951), each chunk compressed independently.
    Deflate = 1,
}

impl TryFrom<u8> for Compression {
    type Error = FrameError;

    fn try_from(v: u8) -> Result<Self, FrameError> {
        match v {
            0 => Ok(Self::None),
            1 => Ok(Self::Deflate),
            other => Err(FrameError::UnknownCompression(other)),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ServerFrame {
    SnapshotBegin {
        /// Output offset the snapshot represents.
        offset: u64,
        /// Total uncompressed snapshot length in bytes.
        len: u64,
        compression: Compression,
    },
    SnapshotChunk(Vec<u8>),
    SnapshotEnd,
    Output {
        offset: u64,
        bytes: Vec<u8>,
    },
    /// The terminal was resized at `offset` (by any client); apply before later output.
    Size {
        offset: u64,
        cols: u16,
        rows: u16,
    },
    Exited {
        code: i32,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ClientFrame {
    /// Bytes for the PTY, already encoded by the client's key/mouse/paste encoders.
    Input(Vec<u8>),
    Resize {
        cols: u16,
        rows: u16,
        cell_width_px: u32,
        cell_height_px: u32,
    },
    /// Discard the stream and send a fresh snapshot.
    Resync,
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum FrameError {
    #[error("empty frame")]
    Empty,
    #[error("unknown frame kind 0x{0:02x}")]
    UnknownKind(u8),
    #[error("frame 0x{kind:02x} too short")]
    Truncated { kind: u8 },
    #[error("unknown compression {0}")]
    UnknownCompression(u8),
}

impl ServerFrame {
    pub fn encode(&self) -> Vec<u8> {
        let mut out;
        match self {
            ServerFrame::SnapshotBegin {
                offset,
                len,
                compression,
            } => {
                out = Vec::with_capacity(18);
                out.push(kind::SNAPSHOT_BEGIN);
                out.extend_from_slice(&offset.to_le_bytes());
                out.extend_from_slice(&len.to_le_bytes());
                out.push(*compression as u8);
            }
            ServerFrame::SnapshotChunk(bytes) => {
                out = Vec::with_capacity(1 + bytes.len());
                out.push(kind::SNAPSHOT_CHUNK);
                out.extend_from_slice(bytes);
            }
            ServerFrame::SnapshotEnd => out = vec![kind::SNAPSHOT_END],
            ServerFrame::Output { offset, bytes } => {
                out = Vec::with_capacity(9 + bytes.len());
                out.push(kind::OUTPUT);
                out.extend_from_slice(&offset.to_le_bytes());
                out.extend_from_slice(bytes);
            }
            ServerFrame::Size { offset, cols, rows } => {
                out = Vec::with_capacity(13);
                out.push(kind::SIZE);
                out.extend_from_slice(&offset.to_le_bytes());
                out.extend_from_slice(&cols.to_le_bytes());
                out.extend_from_slice(&rows.to_le_bytes());
            }
            ServerFrame::Exited { code } => {
                out = Vec::with_capacity(5);
                out.push(kind::EXITED);
                out.extend_from_slice(&code.to_le_bytes());
            }
        }
        out
    }

    pub fn decode(frame: &[u8]) -> Result<Self, FrameError> {
        let (&k, p) = frame.split_first().ok_or(FrameError::Empty)?;
        let mut r = Reader { p, kind: k };
        let f = match k {
            kind::SNAPSHOT_BEGIN => ServerFrame::SnapshotBegin {
                offset: r.u64()?,
                len: r.u64()?,
                compression: Compression::try_from(r.u8()?)?,
            },
            kind::SNAPSHOT_CHUNK => ServerFrame::SnapshotChunk(p.to_vec()),
            kind::SNAPSHOT_END => ServerFrame::SnapshotEnd,
            kind::OUTPUT => ServerFrame::Output {
                offset: r.u64()?,
                bytes: r.rest().to_vec(),
            },
            kind::SIZE => ServerFrame::Size {
                offset: r.u64()?,
                cols: r.u16()?,
                rows: r.u16()?,
            },
            kind::EXITED => ServerFrame::Exited {
                code: r.u32()? as i32,
            },
            other => return Err(FrameError::UnknownKind(other)),
        };
        Ok(f)
    }
}

impl ClientFrame {
    pub fn encode(&self) -> Vec<u8> {
        match self {
            ClientFrame::Input(bytes) => {
                let mut out = Vec::with_capacity(1 + bytes.len());
                out.push(kind::INPUT);
                out.extend_from_slice(bytes);
                out
            }
            ClientFrame::Resize {
                cols,
                rows,
                cell_width_px,
                cell_height_px,
            } => {
                let mut out = Vec::with_capacity(13);
                out.push(kind::RESIZE);
                out.extend_from_slice(&cols.to_le_bytes());
                out.extend_from_slice(&rows.to_le_bytes());
                out.extend_from_slice(&cell_width_px.to_le_bytes());
                out.extend_from_slice(&cell_height_px.to_le_bytes());
                out
            }
            ClientFrame::Resync => vec![kind::RESYNC],
        }
    }

    pub fn decode(frame: &[u8]) -> Result<Self, FrameError> {
        let (&k, p) = frame.split_first().ok_or(FrameError::Empty)?;
        let mut r = Reader { p, kind: k };
        Ok(match k {
            kind::INPUT => ClientFrame::Input(p.to_vec()),
            kind::RESIZE => ClientFrame::Resize {
                cols: r.u16()?,
                rows: r.u16()?,
                cell_width_px: r.u32()?,
                cell_height_px: r.u32()?,
            },
            kind::RESYNC => ClientFrame::Resync,
            other => return Err(FrameError::UnknownKind(other)),
        })
    }
}

struct Reader<'a> {
    p: &'a [u8],
    kind: u8,
}

impl<'a> Reader<'a> {
    fn take<const N: usize>(&mut self) -> Result<[u8; N], FrameError> {
        let (head, rest) = self
            .p
            .split_first_chunk::<N>()
            .ok_or(FrameError::Truncated { kind: self.kind })?;
        self.p = rest;
        Ok(*head)
    }
    fn u8(&mut self) -> Result<u8, FrameError> {
        Ok(self.take::<1>()?[0])
    }
    fn u16(&mut self) -> Result<u16, FrameError> {
        Ok(u16::from_le_bytes(self.take()?))
    }
    fn u32(&mut self) -> Result<u32, FrameError> {
        Ok(u32::from_le_bytes(self.take()?))
    }
    fn u64(&mut self) -> Result<u64, FrameError> {
        Ok(u64::from_le_bytes(self.take()?))
    }
    fn rest(&mut self) -> &'a [u8] {
        std::mem::take(&mut self.p)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn server_frames_round_trip() {
        let frames = [
            ServerFrame::SnapshotBegin {
                offset: 1 << 40,
                len: 37 << 20,
                compression: Compression::Deflate,
            },
            ServerFrame::SnapshotChunk(vec![1, 2, 3]),
            ServerFrame::SnapshotEnd,
            ServerFrame::Output {
                offset: 42,
                bytes: b"hello\r\n".to_vec(),
            },
            ServerFrame::Output {
                offset: 7,
                bytes: vec![],
            },
            ServerFrame::Size {
                offset: 99,
                cols: 120,
                rows: 40,
            },
            ServerFrame::Exited { code: -1 },
        ];
        for f in frames {
            assert_eq!(ServerFrame::decode(&f.encode()).unwrap(), f);
        }
    }

    #[test]
    fn client_frames_round_trip() {
        let frames = [
            ClientFrame::Input(b"ls\r".to_vec()),
            ClientFrame::Resize {
                cols: 80,
                rows: 24,
                cell_width_px: 18,
                cell_height_px: 36,
            },
            ClientFrame::Resync,
        ];
        for f in frames {
            assert_eq!(ClientFrame::decode(&f.encode()).unwrap(), f);
        }
    }

    #[test]
    fn rejects_bad_frames() {
        assert_eq!(ServerFrame::decode(&[]), Err(FrameError::Empty));
        assert_eq!(
            ServerFrame::decode(&[0x7f]),
            Err(FrameError::UnknownKind(0x7f))
        );
        assert_eq!(
            ServerFrame::decode(&[kind::OUTPUT, 1, 2]),
            Err(FrameError::Truncated { kind: kind::OUTPUT })
        );
        assert_eq!(
            ClientFrame::decode(&[kind::RESIZE, 80, 0]),
            Err(FrameError::Truncated { kind: kind::RESIZE })
        );
    }
}
