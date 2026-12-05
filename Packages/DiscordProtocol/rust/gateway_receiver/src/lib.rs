//! Receive-side JSON parsing for the Gateway.
//!
//! A payload is parsed once here and handed to Swift as a flat buffer, so Swift never runs
//! `Codable`'s value-by-value type probing over the (often multi-megabyte) READY and
//! GUILD_CREATE frames. Layout, all integers little-endian:
//!   0 null | 1 false | 2 true | 3 f64 (8 bytes) | 4 string: u32 len + UTF-8
//!   5 array: u32 count + values | 6 object: u32 count + (u32 key len + UTF-8 key + value)*

mod stream;

use serde_json::Value;
use stream::{Failure, StreamDecoder};

fn put_len(out: &mut Vec<u8>, len: usize) {
    out.extend_from_slice(&(len as u32).to_le_bytes());
}

fn put_str(out: &mut Vec<u8>, s: &str) {
    put_len(out, s.len());
    out.extend_from_slice(s.as_bytes());
}

fn encode(value: &Value, out: &mut Vec<u8>) {
    match value {
        Value::Null => out.push(0),
        Value::Bool(false) => out.push(1),
        Value::Bool(true) => out.push(2),
        Value::Number(n) => {
            out.push(3);
            out.extend_from_slice(&n.as_f64().unwrap_or(f64::NAN).to_le_bytes());
        }
        Value::String(s) => {
            out.push(4);
            put_str(out, s);
        }
        Value::Array(items) => {
            out.push(5);
            put_len(out, items.len());
            items.iter().for_each(|item| encode(item, out));
        }
        Value::Object(map) => {
            out.push(6);
            put_len(out, map.len());
            for (key, item) in map {
                put_str(out, key);
                encode(item, out);
            }
        }
    }
}

/// # Safety
/// `data` must point to `len` readable bytes; `out` and `out_len` must be valid for writes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_parse(data: *const u8, len: usize, out: *mut *mut u8, out_len: *mut usize) -> i32 {
    let bytes = unsafe { std::slice::from_raw_parts(data, len) };
    let Ok(value) = serde_json::from_slice::<Value>(bytes) else { return 1 };
    let mut buffer = Vec::with_capacity(len + len / 4);
    encode(&value, &mut buffer);
    buffer.shrink_to_fit();
    let mut buffer = std::mem::ManuallyDrop::new(buffer);
    unsafe {
        *out = buffer.as_mut_ptr();
        *out_len = buffer.len();
    }
    0
}

/// # Safety
/// `ptr` and `len` must be exactly what `gw_parse` returned.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_free(ptr: *mut u8, len: usize) {
    drop(unsafe { Vec::from_raw_parts(ptr, len, len) });
}

pub struct GwDecoder(StreamDecoder);

#[unsafe(no_mangle)]
pub extern "C" fn gw_decoder_new(kind: i32, max_compressed: usize, max_decompressed: usize) -> *mut GwDecoder {
    match StreamDecoder::new(kind == 1, max_compressed, max_decompressed) {
        Some(decoder) => Box::into_raw(Box::new(GwDecoder(decoder))),
        None => std::ptr::null_mut(),
    }
}

/// # Safety
/// `decoder` must come from `gw_decoder_new` and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_decoder_free(decoder: *mut GwDecoder) {
    if !decoder.is_null() {
        drop(unsafe { Box::from_raw(decoder) });
    }
}

/// # Safety
/// `decoder` is live and not used concurrently; `data` has `len` readable bytes; `out`, `out_len` and
/// `observed` are valid for writes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_decoder_append(
    decoder: *mut GwDecoder,
    data: *const u8,
    len: usize,
    out: *mut *mut u8,
    out_len: *mut usize,
    observed: *mut usize,
) -> i32 {
    let (decoder, bytes) = unsafe { (&mut (*decoder).0, std::slice::from_raw_parts(data, len)) };
    let payloads = match decoder.append(bytes) {
        Ok(payloads) => payloads,
        Err(failure) => {
            let (code, seen) = match failure {
                Failure::CompressedLimit(n) => (1, n),
                Failure::DecompressedLimit(n) => (2, n),
                Failure::Corrupt => (3, 0),
            };
            unsafe { *observed = seen };
            return code;
        }
    };
    let mut buffer = Vec::with_capacity(4 + payloads.iter().map(|p| p.len() + 4).sum::<usize>());
    put_len(&mut buffer, payloads.len());
    for payload in &payloads {
        put_len(&mut buffer, payload.len());
        buffer.extend_from_slice(payload);
    }
    buffer.shrink_to_fit();
    let mut buffer = std::mem::ManuallyDrop::new(buffer);
    unsafe {
        *out = buffer.as_mut_ptr();
        *out_len = buffer.len();
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_a_dispatch() {
        let json = br#"{"op":0,"s":7,"t":"READY","d":{"a":[1,2.5,null,true],"n":"x"}}"#;
        let (mut p, mut n) = (std::ptr::null_mut(), 0usize);
        assert_eq!(unsafe { gw_parse(json.as_ptr(), json.len(), &mut p, &mut n) }, 0);
        let buf = unsafe { std::slice::from_raw_parts(p, n) };
        assert_eq!(buf[0], 6);
        assert_eq!(u32::from_le_bytes(buf[1..5].try_into().unwrap()), 4);
        unsafe { gw_free(p, n) };
    }

    #[test]
    fn zstd_stream_keeps_context_across_messages() {
        use std::io::Write;
        let mut enc = zstd::stream::write::Encoder::new(Vec::new(), 1).unwrap();
        enc.write_all(br#"{"op":10}"#).unwrap();
        enc.flush().unwrap();
        let first = enc.get_ref().clone();
        enc.write_all(br#"{"op":11}"#).unwrap();
        enc.flush().unwrap();
        let all = enc.get_ref().clone();
        let mut decoder = StreamDecoder::new(true, 1 << 20, 1 << 20).unwrap();
        assert_eq!(decoder.append(&first).ok().unwrap(), vec![br#"{"op":10}"#.to_vec()]);
        assert_eq!(decoder.append(&all[first.len()..]).ok().unwrap(), vec![br#"{"op":11}"#.to_vec()]);
    }

    #[test]
    fn zstd_enforces_limits() {
        let mut decoder = StreamDecoder::new(true, 4, 1 << 20).unwrap();
        assert!(matches!(decoder.append(&[0u8; 5]), Err(Failure::CompressedLimit(5))));
    }

    #[test]
    fn zlib_stream_inflates_sync_flushed_frames() {
        use flate2::{Compress, Compression, FlushCompress};
        let mut c = Compress::new(Compression::fast(), false);
        let mut frames = vec![];
        for text in [&br#"{"op":10}"#[..], &br#"{"op":11}"#[..]] {
            let mut out = vec![0u8; 256];
            let before = c.total_out();
            c.compress(text, &mut out, FlushCompress::Sync).unwrap();
            out.truncate((c.total_out() - before) as usize);
            frames.push(out);
        }
        let mut decoder = StreamDecoder::new(false, 1 << 20, 1 << 20).unwrap();
        let joined: Vec<u8> = frames.concat();
        let payloads = decoder.append(&joined).ok().unwrap();
        assert_eq!(payloads, vec![br#"{"op":10}"#.to_vec(), br#"{"op":11}"#.to_vec()]);
    }

    #[test]
    fn rejects_garbage() {
        let (mut p, mut n) = (std::ptr::null_mut(), 0usize);
        assert_eq!(unsafe { gw_parse(b"{".as_ptr(), 1, &mut p, &mut n) }, 1);
    }
}
