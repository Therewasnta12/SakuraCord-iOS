//! Streaming decompression of Gateway WebSocket messages: Discord shares one zlib or zstd context
//! across the whole connection, so the decoder keeps its state between messages.

use flate2::{Decompress, FlushDecompress, Status};
use zstd::stream::raw::{Decoder as ZstdDecoder, InBuffer, Operation, OutBuffer};

const CHUNK: usize = 64 * 1024;
const SYNC_FLUSH: [u8; 4] = [0x00, 0x00, 0xFF, 0xFF];

pub enum Failure {
    CompressedLimit(usize),
    DecompressedLimit(usize),
    Corrupt,
}

enum Inner {
    Zlib { inflater: Decompress, pending: Vec<u8> },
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
            Inner::Zlib { inflater: Decompress::new(false), pending: Vec::new() }
        };
        Some(Self { inner, max_compressed, max_decompressed })
    }

    pub fn append(&mut self, data: &[u8]) -> Result<Vec<Vec<u8>>, Failure> {
        let (max_compressed, max_decompressed) = (self.max_compressed, self.max_decompressed);
        match &mut self.inner {
            Inner::Zstd(decoder) => {
                if data.len() > max_compressed {
                    return Err(Failure::CompressedLimit(data.len()));
                }
                if data.is_empty() {
                    return Ok(vec![]);
                }
                let output = zstd_message(decoder, data, max_decompressed)?;
                Ok(if output.is_empty() { vec![] } else { vec![output] })
            }
            Inner::Zlib { inflater, pending } => {
                if data.len() > max_compressed.saturating_sub(pending.len()) {
                    return Err(Failure::CompressedLimit(pending.len() + data.len()));
                }
                pending.extend_from_slice(data);
                let mut payloads = vec![];
                while let Some(end) = pending.windows(4).position(|w| w == SYNC_FLUSH).map(|i| i + 4) {
                    let frame: Vec<u8> = pending.drain(..end).collect();
                    payloads.push(inflate_frame(inflater, &frame, max_decompressed)?);
                }
                Ok(payloads)
            }
        }
    }
}

fn zstd_message(decoder: &mut ZstdDecoder<'static>, data: &[u8], limit: usize) -> Result<Vec<u8>, Failure> {
    let mut output = Vec::new();
    let mut input = InBuffer::around(data);
    let mut chunk = vec![0u8; CHUNK];
    loop {
        let before = input.pos;
        let mut out = OutBuffer::around(&mut chunk[..]);
        decoder.run(&mut input, &mut out).map_err(|_| Failure::Corrupt)?;
        let produced = out.pos();
        if output.len() + produced > limit {
            return Err(Failure::DecompressedLimit(output.len() + produced));
        }
        output.extend_from_slice(&chunk[..produced]);
        // The last input byte can be consumed while output is still buffered, so drain until a short read.
        if input.pos == data.len() && produced < CHUNK {
            return Ok(output);
        }
        if input.pos <= before && produced == 0 {
            return Err(Failure::Corrupt);
        }
    }
}

fn inflate_frame(inflater: &mut Decompress, frame: &[u8], limit: usize) -> Result<Vec<u8>, Failure> {
    // The first frame carries a zlib header, which a raw inflater must not see.
    let mut input = if matches!(frame, [0x78, 0x9C | 0xDA | 0x01, ..]) { &frame[2..] } else { frame };
    let mut output = Vec::new();
    let mut chunk = vec![0u8; CHUNK];
    loop {
        let (in_before, out_before) = (inflater.total_in(), inflater.total_out());
        let status = inflater.decompress(input, &mut chunk, FlushDecompress::Sync).map_err(|_| Failure::Corrupt)?;
        let consumed = (inflater.total_in() - in_before) as usize;
        let produced = (inflater.total_out() - out_before) as usize;
        input = &input[consumed..];
        if output.len() + produced > limit {
            return Err(Failure::DecompressedLimit(output.len() + produced));
        }
        output.extend_from_slice(&chunk[..produced]);
        if status == Status::StreamEnd || (input.is_empty() && produced < CHUNK) {
            return Ok(output);
        }
        if consumed == 0 && produced == 0 {
            return Err(Failure::Corrupt);
        }
    }
}
