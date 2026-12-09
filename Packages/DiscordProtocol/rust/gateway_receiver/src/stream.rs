//! Streaming decompression of Gateway WebSocket messages: Discord shares one zlib or zstd context
//! across the whole connection, so the decoder keeps its state between messages.
//!
//! Payloads are decompressed straight into the caller's framed output buffer (u32 length + bytes),
//! so each payload is written once on the Rust side and never copied again.

use flate2::{Decompress, FlushDecompress, Status};
use zstd::stream::raw::{Decoder as ZstdDecoder, InBuffer, Operation, OutBuffer};

const SYNC_FLUSH: [u8; 4] = [0x00, 0x00, 0xFF, 0xFF];
const MIN_ROOM: usize = 32 * 1024;

pub enum Failure {
    CompressedLimit(usize),
    DecompressedLimit(usize),
    Corrupt,
}

enum Inner {
    Zlib { inflater: Decompress, pending: Vec<u8>, header_skipped: bool },
    Zstd(ZstdDecoder<'static>),
}

pub struct StreamDecoder {
    inner: Inner,
    max_compressed: usize,
    max_decompressed: usize,
}

impl StreamDecoder {
    pub fn new(zstd: bool, max_compressed: usize, max_decompressed: usize) -> Option<Self> {
        let inner = if zstd {
            Inner::Zstd(ZstdDecoder::new().ok()?)
        } else {
            Inner::Zlib { inflater: Decompress::new(false), pending: Vec::new(), header_skipped: false }
        };
        Some(Self { inner, max_compressed, max_decompressed })
    }

    /// Appends the payload this message completes, if any, to `out` as u32 length + bytes; returns how many (0 or 1).
    pub fn append(&mut self, data: &[u8], out: &mut Vec<u8>) -> Result<u32, Failure> {
        let limit = self.max_decompressed;
        match &mut self.inner {
            Inner::Zstd(decoder) => {
                if data.len() > self.max_compressed {
                    return Err(Failure::CompressedLimit(data.len()));
                }
                if data.is_empty() {
                    return Ok(0);
                }
                framed(out, data.len(), |out, start| zstd_into(decoder, data, out, start, limit))
            }
            Inner::Zlib { inflater, pending, header_skipped } => {
                if data.len() > self.max_compressed.saturating_sub(pending.len()) {
                    return Err(Failure::CompressedLimit(pending.len() + data.len()));
                }
                // Discord ends every complete zlib message with a sync flush. Only the suffix marks a boundary:
                // the same four bytes can occur inside compressed data.
                if pending.is_empty() {
                    if data.ends_with(&SYNC_FLUSH) {
                        return framed(out, data.len(), |out, start| inflate_into(inflater, header_skipped, data, out, start, limit));
                    }
                    pending.extend_from_slice(data);
                    return Ok(0);
                }
                pending.extend_from_slice(data);
                if !pending.ends_with(&SYNC_FLUSH) {
                    return Ok(0);
                }
                let result = framed(out, pending.len(), |out, start| inflate_into(inflater, header_skipped, pending, out, start, limit));
                pending.clear();
                result
            }
        }
    }
}

/// Reserves a length prefix, lets `fill` append the payload after it, then patches the length in.
fn framed(out: &mut Vec<u8>, compressed: usize, fill: impl FnOnce(&mut Vec<u8>, usize) -> Result<(), Failure>) -> Result<u32, Failure> {
    let prefix = out.len();
    out.extend_from_slice(&[0; 4]);
    // Gateway payloads usually compress about 8x; reserving that up front avoids most regrowth.
    out.reserve(compressed.saturating_mul(8).max(MIN_ROOM));
    let start = out.len();
    fill(out, start)?;
    let produced = out.len() - start;
    if produced == 0 {
        out.truncate(prefix);
        return Ok(0);
    }
    out[prefix..start].copy_from_slice(&(produced as u32).to_le_bytes());
    Ok(1)
}

fn ensure_room(out: &mut Vec<u8>) {
    if out.capacity() - out.len() < MIN_ROOM {
        out.reserve(out.len().max(MIN_ROOM));
    }
}

fn zstd_into(decoder: &mut ZstdDecoder<'static>, data: &[u8], out: &mut Vec<u8>, start: usize, limit: usize) -> Result<(), Failure> {
    let mut input = InBuffer::around(data);
    loop {
        ensure_room(out);
        let (in_before, out_before) = (input.pos, out.len());
        let filled = {
            let mut buffer = OutBuffer::around_pos(out, out_before);
            decoder.run(&mut input, &mut buffer).map_err(|_| Failure::Corrupt)?;
            buffer.pos() == buffer.capacity()
        };
        if out.len() - start > limit {
            return Err(Failure::DecompressedLimit(out.len() - start));
        }
        // The last input byte can be consumed while output is still buffered, so drain until output has room left.
        if input.pos == data.len() && !filled {
            return Ok(());
        }
        if input.pos == in_before && out.len() == out_before {
            return Err(Failure::Corrupt);
        }
    }
}

fn inflate_into(
    inflater: &mut Decompress,
    header_skipped: &mut bool,
    frame: &[u8],
    out: &mut Vec<u8>,
    start: usize,
    limit: usize,
) -> Result<(), Failure> {
    // Only the connection's first frame carries the zlib header, which a raw inflater must not see.
    let mut input = frame;
    if !*header_skipped {
        if let [0x78, 0x01 | 0x5E | 0x9C | 0xDA, rest @ ..] = frame {
            input = rest;
        }
        *header_skipped = true;
    }
    loop {
        ensure_room(out);
        let (in_before, out_before) = (inflater.total_in(), out.len());
        let status = inflater.decompress_vec(input, out, FlushDecompress::Sync).map_err(|_| Failure::Corrupt)?;
        input = &input[(inflater.total_in() - in_before) as usize..];
        if out.len() - start > limit {
            return Err(Failure::DecompressedLimit(out.len() - start));
        }
        let has_room = out.len() < out.capacity();
        if status == Status::StreamEnd || (input.is_empty() && has_room) {
            return Ok(());
        }
        if inflater.total_in() == in_before && out.len() == out_before {
            return Err(Failure::Corrupt);
        }
    }
}
