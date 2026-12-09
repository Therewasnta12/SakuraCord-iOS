//! Receive-side JSON parsing for the Gateway.
//!
//! A payload is transcoded straight from JSON text into a flat buffer for Swift, without building an
//! intermediate tree, so Swift never runs `Codable`'s value-by-value type probing over the (often
//! multi-megabyte) READY and GUILD_CREATE frames. Layout, all integers little-endian:
//!   0 null | 1 false | 2 true | 3 f64 (8 bytes) | 4 string: u32 len + UTF-8
//!   5 array: u32 count + values | 6 object: u32 count + (u32 key len + UTF-8 key + value)*

mod net;
mod stream;

use std::fmt;

use serde::de::{DeserializeSeed, Deserializer, Error, MapAccess, SeqAccess, Visitor};
use stream::{Failure, StreamDecoder};

fn put_len(out: &mut Vec<u8>, len: usize) {
    out.extend_from_slice(&(len as u32).to_le_bytes());
}

fn put_str(out: &mut Vec<u8>, s: &str) {
    put_len(out, s.len());
    out.extend_from_slice(s.as_bytes());
}

/// Writes the next JSON value into the buffer as it is parsed.
struct Value<'a>(&'a mut Vec<u8>);

/// Writes the next object key (u32 len + UTF-8, no tag).
struct Key<'a>(&'a mut Vec<u8>);

/// Reserves a u32 count, runs `fill`, then patches the count it returns in.
fn counted<E>(out: &mut Vec<u8>, tag: u8, fill: impl FnOnce(&mut Vec<u8>) -> Result<usize, E>) -> Result<(), E> {
    out.push(tag);
    let at = out.len();
    out.extend_from_slice(&[0; 4]);
    let count = fill(out)?;
    out[at..at + 4].copy_from_slice(&(count as u32).to_le_bytes());
    Ok(())
}

impl<'de> DeserializeSeed<'de> for Value<'_> {
    type Value = ();
    fn deserialize<D: Deserializer<'de>>(self, deserializer: D) -> Result<(), D::Error> {
        deserializer.deserialize_any(self)
    }
}

impl<'de> Visitor<'de> for Value<'_> {
    type Value = ();

    fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str("a JSON value")
    }
    fn visit_unit<E: Error>(self) -> Result<(), E> {
        self.0.push(0);
        Ok(())
    }
    fn visit_bool<E: Error>(self, v: bool) -> Result<(), E> {
        self.0.push(if v { 2 } else { 1 });
        Ok(())
    }
    fn visit_f64<E: Error>(self, v: f64) -> Result<(), E> {
        self.0.push(3);
        self.0.extend_from_slice(&v.to_le_bytes());
        Ok(())
    }
    fn visit_i64<E: Error>(self, v: i64) -> Result<(), E> {
        self.visit_f64(v as f64)
    }
    fn visit_u64<E: Error>(self, v: u64) -> Result<(), E> {
        self.visit_f64(v as f64)
    }
    fn visit_str<E: Error>(self, v: &str) -> Result<(), E> {
        self.0.push(4);
        put_str(self.0, v);
        Ok(())
    }
    fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<(), A::Error> {
        counted(self.0, 5, |out| {
            let mut count = 0;
            while seq.next_element_seed(Value(out))?.is_some() {
                count += 1;
            }
            Ok(count)
        })
    }
    fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<(), A::Error> {
        counted(self.0, 6, |out| {
            let mut count = 0;
            while map.next_key_seed(Key(out))?.is_some() {
                map.next_value_seed(Value(out))?;
                count += 1;
            }
            Ok(count)
        })
    }
}

impl<'de> DeserializeSeed<'de> for Key<'_> {
    type Value = ();
    fn deserialize<D: Deserializer<'de>>(self, deserializer: D) -> Result<(), D::Error> {
        deserializer.deserialize_str(self)
    }
}

impl<'de> Visitor<'de> for Key<'_> {
    type Value = ();

    fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str("an object key")
    }
    fn visit_str<E: Error>(self, v: &str) -> Result<(), E> {
        put_str(self.0, v);
        Ok(())
    }
}

fn transcode(json: &[u8], out: &mut Vec<u8>) -> serde_json::Result<()> {
    let mut deserializer = serde_json::Deserializer::from_slice(json);
    Value(out).deserialize(&mut deserializer)?;
    deserializer.end()
}

/// # Safety
/// `data` must point to `len` readable bytes; `out` and `out_len` must be valid for writes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_parse(data: *const u8, len: usize, out: *mut *mut u8, out_len: *mut usize) -> i32 {
    let bytes = unsafe { std::slice::from_raw_parts(data, len) };
    let mut buffer = Vec::with_capacity(len + len / 4);
    if transcode(bytes, &mut buffer).is_err() {
        return 1;
    }
    release(buffer, out, out_len);
    0
}

/// # Safety
/// `ptr` and `len` must be exactly what `gw_parse` returned.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_free(ptr: *mut u8, len: usize) {
    drop(unsafe { Vec::from_raw_parts(ptr, len, len) });
}

/// `gw_free` rebuilds the Vec with capacity == len, which `shrink_to_fit` alone does not guarantee.
fn release(buffer: Vec<u8>, out: *mut *mut u8, out_len: *mut usize) {
    let mut buffer = std::mem::ManuallyDrop::new(buffer.into_boxed_slice().into_vec());
    unsafe {
        *out = buffer.as_mut_ptr();
        *out_len = buffer.len();
    }
}

pub struct GwSocket(net::Socket);

/// # Safety
/// `url` is a NUL-terminated string; `out` is valid for writes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_ws_connect(url: *const std::ffi::c_char, max_message: usize, out: *mut *mut GwSocket) -> i32 {
    let Ok(url) = unsafe { std::ffi::CStr::from_ptr(url) }.to_str() else { return 1 };
    match net::Socket::connect(url, max_message) {
        Some(socket) => {
            unsafe { *out = Box::into_raw(Box::new(GwSocket(socket))) };
            0
        }
        None => 1,
    }
}

/// Blocks for the next data message. Returns 0 with `*kind` 0 (text) or 1 (binary), 1 once closed, 2 on failure.
///
/// # Safety
/// `socket` is live; `kind`, `out` and `out_len` are valid for writes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_ws_receive(socket: *mut GwSocket, kind: *mut i32, out: *mut *mut u8, out_len: *mut usize) -> i32 {
    match unsafe { &(*socket).0 }.receive() {
        net::Received::Text(bytes) => {
            unsafe { *kind = 0 };
            release(bytes, out, out_len);
            0
        }
        net::Received::Binary(bytes) => {
            unsafe { *kind = 1 };
            release(bytes, out, out_len);
            0
        }
        net::Received::Closed => 1,
        net::Received::Failed => 2,
    }
}

/// # Safety
/// `socket` is live; `data` has `len` readable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_ws_send(socket: *mut GwSocket, data: *const u8, len: usize) -> i32 {
    let bytes = unsafe { std::slice::from_raw_parts(data, len) };
    if unsafe { &(*socket).0 }.send(bytes) { 0 } else { 1 }
}

/// # Safety
/// `socket` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_ws_close(socket: *mut GwSocket, code: i32) {
    unsafe { &(*socket).0 }.close(code as u16);
}

/// # Safety
/// `socket` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_ws_close_code(socket: *mut GwSocket) -> i32 {
    unsafe { &(*socket).0 }.close_code()
}

/// # Safety
/// `socket` came from `gw_ws_connect` and is not used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_ws_free(socket: *mut GwSocket) {
    if !socket.is_null() {
        drop(unsafe { Box::from_raw(socket) });
    }
}

/// Performs one HTTPS request. On success `*out` holds a u16 status, a u32 header length, the `Name: value`
/// header lines, then the body. Returns 1 for an invalid request, 2 on timeout, 3 on a connection failure.
///
/// # Safety
/// The strings are NUL-terminated; `body` has `body_len` readable bytes; `out` and `out_len` are valid for writes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gw_http_request(
    method: *const std::ffi::c_char,
    url: *const std::ffi::c_char,
    headers: *const std::ffi::c_char,
    body: *const u8,
    body_len: usize,
    timeout_ms: u32,
    out: *mut *mut u8,
    out_len: *mut usize,
) -> i32 {
    let text = |p: *const std::ffi::c_char| unsafe { std::ffi::CStr::from_ptr(p) }.to_str().ok();
    let (Some(method), Some(url), Some(headers)) = (text(method), text(url), text(headers)) else { return 1 };
    let body = unsafe { std::slice::from_raw_parts(body, body_len) };
    match net::http(method, url, headers, body, std::time::Duration::from_millis(timeout_ms as u64)) {
        Ok(response) => {
            let mut buffer = Vec::with_capacity(6 + response.headers.len() + response.body.len());
            buffer.extend_from_slice(&response.status.to_le_bytes());
            put_len(&mut buffer, response.headers.len());
            buffer.extend_from_slice(response.headers.as_bytes());
            buffer.extend_from_slice(&response.body);
            release(buffer, out, out_len);
            0
        }
        Err(net::HttpFailure::Invalid) => 1,
        Err(net::HttpFailure::TimedOut) => 2,
        Err(net::HttpFailure::Connection) => 3,
    }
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
    let mut buffer = vec![0; 4];
    let count = match decoder.append(bytes, &mut buffer) {
        Ok(count) => count,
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
    buffer[..4].copy_from_slice(&count.to_le_bytes());
    release(buffer, out, out_len);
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

    /// The single payload one message completes, or None.
    fn payload(decoder: &mut StreamDecoder, message: &[u8]) -> Option<Vec<u8>> {
        let mut out = vec![];
        match decoder.append(message, &mut out).ok().unwrap() {
            0 => None,
            _ => Some(out[4..].to_vec()),
        }
    }

    #[test]
    fn transcodes_escapes_and_keeps_key_order() {
        let mut out = vec![];
        transcode(br#"{"b\u0041":"x\n","a":[]}"#, &mut out).unwrap();
        let expected = [&[6u8, 2, 0, 0, 0, 2, 0, 0, 0][..], b"bA", &[4, 2, 0, 0, 0], b"x\n", &[1, 0, 0, 0], b"a", &[5, 0, 0, 0, 0]].concat();
        assert_eq!(out, expected);
        assert!(transcode(b"{} trailing", &mut vec![]).is_err());
    }

    #[test]
    fn zstd_stream_keeps_context_across_messages() {
        use std::io::Write;
        let mut enc = zstd::stream::write::Encoder::new(Vec::new(), 1).unwrap();
        enc.write_all(br#"{"op":10}"#).unwrap();
        enc.flush().unwrap();
        let first = enc.get_ref().clone();
        let big = vec![b'x'; 300_000];
        enc.write_all(&big).unwrap();
        enc.flush().unwrap();
        let all = enc.get_ref().clone();
        let mut decoder = StreamDecoder::new(true, 1 << 20, 1 << 20).unwrap();
        assert_eq!(payload(&mut decoder, &first).unwrap(), br#"{"op":10}"#);
        assert_eq!(payload(&mut decoder, &all[first.len()..]).unwrap(), big);
    }

    #[test]
    fn zstd_enforces_limits() {
        let mut decoder = StreamDecoder::new(true, 4, 1 << 20).unwrap();
        assert!(matches!(decoder.append(&[0u8; 5], &mut vec![]), Err(Failure::CompressedLimit(5))));
    }

    #[test]
    fn zlib_stream_inflates_header_and_fragmented_messages() {
        use flate2::{Compress, Compression, FlushCompress};
        let mut c = Compress::new(Compression::fast(), true);
        let texts = [br#"{"op":10}"#.to_vec(), vec![b'y'; 200_000]];
        let frames: Vec<Vec<u8>> = texts
            .iter()
            .map(|text| {
                let mut out = Vec::with_capacity(text.len() + 1024);
                c.compress_vec(text, &mut out, FlushCompress::Sync).unwrap();
                out
            })
            .collect();
        let mut decoder = StreamDecoder::new(false, 1 << 20, 1 << 20).unwrap();
        assert_eq!(payload(&mut decoder, &frames[0]).unwrap(), texts[0]);
        let (head, tail) = frames[1].split_at(frames[1].len() / 2);
        assert_eq!(payload(&mut decoder, head), None);
        assert_eq!(payload(&mut decoder, tail).unwrap(), texts[1]);
    }

    #[test]
    fn zlib_enforces_decompressed_limit() {
        use flate2::{Compress, Compression, FlushCompress};
        let mut c = Compress::new(Compression::fast(), true);
        let mut frame = Vec::with_capacity(4096);
        c.compress_vec(&[b'z'; 100_000], &mut frame, FlushCompress::Sync).unwrap();
        let mut decoder = StreamDecoder::new(false, 1 << 20, 1000).unwrap();
        assert!(matches!(decoder.append(&frame, &mut vec![]), Err(Failure::DecompressedLimit(_))));
    }

    /// Live checks against Discord's public, unauthenticated endpoints: `cargo test -- --ignored`.
    #[test]
    #[ignore]
    fn http_gets_the_public_gateway_url() {
        let r = net::http("GET", "https://discord.com/api/v10/gateway", "User-Agent: sakuracord-test", &[], std::time::Duration::from_secs(20)).ok().unwrap();
        assert_eq!(r.status, 200);
        assert!(String::from_utf8_lossy(&r.body).contains("wss://gateway.discord.gg"));
    }

    #[test]
    #[ignore]
    fn websocket_receives_hello() {
        let socket = net::Socket::connect("wss://gateway.discord.gg/?v=10&encoding=json", 1 << 20).expect("connects");
        let net::Received::Text(hello) = socket.receive() else { panic!("expected text") };
        assert!(String::from_utf8_lossy(&hello).contains("\"op\":10"));
        socket.close(1000);
        assert_eq!(socket.close_code(), 1000);
    }

    #[test]
    fn rejects_garbage() {
        let (mut p, mut n) = (std::ptr::null_mut(), 0usize);
        assert_eq!(unsafe { gw_parse(b"{".as_ptr(), 1, &mut p, &mut n) }, 1);
    }
}
