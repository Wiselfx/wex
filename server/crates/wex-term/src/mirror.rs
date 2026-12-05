//! A client-side mirror of a block: applies data-channel frames to a local terminal.
//!
//! This is the reference implementation the Swift app follows, and what the server's
//! end-to-end tests use to check that a client sees exactly the server's terminal.
//!
//! Simplification versus the app: live output that arrives while a snapshot is still
//! streaming is held until `SnapshotEnd`, because the Rust bindings expose the terminal only
//! immutably during an incremental decode. The app decodes to READY first and interleaves.
//! The mirror never answers queries: only the server's terminal does.

use std::io::Read;

use flate2::read::DeflateDecoder;
use libghostty_vt::{Terminal, error::Error as VtError, snapshot::Decoder};
use wex_protocol::{
    data::{Compression, ServerFrame},
    snapshot::{FramingError, RecordIndex},
};

#[derive(Debug, thiserror::Error)]
pub enum MirrorError {
    #[error("frame out of order: {0}")]
    Protocol(&'static str),
    #[error("gap in output stream: expected offset {expected}, got {got}")]
    Gap { expected: u64, got: u64 },
    #[error("snapshot framing: {0}")]
    Framing(#[from] FramingError),
    #[error("snapshot decompression: {0}")]
    Decompress(#[from] std::io::Error),
    #[error("libghostty: {0:?}")]
    Vt(VtError),
}

impl From<VtError> for MirrorError {
    fn from(e: VtError) -> Self {
        MirrorError::Vt(e)
    }
}

enum Pending {
    Output(Vec<u8>),
    Size(u16, u16),
}

struct Incoming {
    offset: u64,
    compression: Compression,
    buf: Vec<u8>,
    index: RecordIndex,
    held: Vec<(u64, Pending)>,
}

#[derive(Default)]
pub struct Mirror {
    term: Option<Terminal<'static>>,
    /// Offset the next output byte must have.
    expected: u64,
    incoming: Option<Incoming>,
    exit_code: Option<i32>,
}

impl Mirror {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn apply(&mut self, frame: ServerFrame) -> Result<(), MirrorError> {
        match frame {
            ServerFrame::SnapshotBegin {
                offset,
                compression,
                len,
            } => {
                self.incoming = Some(Incoming {
                    offset,
                    compression,
                    buf: Vec::with_capacity(len.min(256 << 20) as usize),
                    index: RecordIndex::new(),
                    held: Vec::new(),
                });
            }
            ServerFrame::SnapshotChunk(bytes) => {
                let inc = self
                    .incoming
                    .as_mut()
                    .ok_or(MirrorError::Protocol("chunk without begin"))?;
                match inc.compression {
                    Compression::None => inc.buf.extend_from_slice(&bytes),
                    Compression::Deflate => {
                        DeflateDecoder::new(&bytes[..]).read_to_end(&mut inc.buf)?;
                    }
                }
                inc.index.extend(&inc.buf)?;
            }
            ServerFrame::SnapshotEnd => {
                let inc = self
                    .incoming
                    .take()
                    .ok_or(MirrorError::Protocol("end without begin"))?;
                if inc.index.finish_end().is_none() {
                    return Err(FramingError::Incomplete.into());
                }
                let mut decoder = Decoder::new_buf(&inc.buf)?;
                decoder.set_compress_history_enabled(true)?;
                self.term = Some(decoder.decode()?);
                self.expected = inc.offset;
                for (offset, p) in inc.held {
                    self.apply_live(offset, p)?;
                }
            }
            ServerFrame::Output { offset, bytes } => {
                if let Some(inc) = self.incoming.as_mut() {
                    inc.held.push((offset, Pending::Output(bytes)));
                } else {
                    self.apply_live(offset, Pending::Output(bytes))?;
                }
            }
            ServerFrame::Size { offset, cols, rows } => {
                if let Some(inc) = self.incoming.as_mut() {
                    inc.held.push((offset, Pending::Size(cols, rows)));
                } else {
                    self.apply_live(offset, Pending::Size(cols, rows))?;
                }
            }
            ServerFrame::Exited { code } => self.exit_code = Some(code),
        }
        Ok(())
    }

    fn apply_live(&mut self, offset: u64, p: Pending) -> Result<(), MirrorError> {
        let term = self
            .term
            .as_mut()
            .ok_or(MirrorError::Protocol("output before snapshot"))?;
        if offset != self.expected {
            return Err(MirrorError::Gap {
                expected: self.expected,
                got: offset,
            });
        }
        match p {
            Pending::Output(bytes) => {
                term.vt_write(&bytes);
                self.expected += bytes.len() as u64;
            }
            Pending::Size(cols, rows) => {
                let (w, h) = (term.width_px()?, term.height_px()?);
                let (old_cols, old_rows) = (
                    u32::from(term.cols()?.max(1)),
                    u32::from(term.rows()?.max(1)),
                );
                term.resize(cols, rows, w / old_cols, h / old_rows)?;
            }
        }
        Ok(())
    }

    /// True once a snapshot has been applied.
    pub fn is_live(&self) -> bool {
        self.term.is_some() && self.incoming.is_none()
    }

    pub fn offset(&self) -> u64 {
        self.expected
    }

    pub fn exit_code(&self) -> Option<i32> {
        self.exit_code
    }

    pub fn terminal(&self) -> Option<&Terminal<'static>> {
        self.term.as_ref()
    }

    /// Plain text of the mirrored terminal (history and screen).
    pub fn plain_text(&self) -> Result<String, MirrorError> {
        let term = self
            .term
            .as_ref()
            .ok_or(MirrorError::Protocol("no snapshot yet"))?;
        Ok(crate::engine::plain_text(term)?)
    }
}
