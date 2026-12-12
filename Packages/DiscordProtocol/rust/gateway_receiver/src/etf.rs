//! Receive-side ETF (Erlang External Term Format) parsing for the Gateway: the same flat buffer `gw_parse`
//! produces for JSON, written straight from the wire bytes. It mirrors `ETFParser` in `GatewayCodec.swift`
//! (same term subset, limits and JSON mapping); the few rare shapes it does not handle return `None` and Swift
//! parses those itself, so the two paths cannot disagree.

use crate::MAX_EXACT;

const MAX_DEPTH: usize = 96;
const MAX_COUNT: u32 = 16 * 1024 * 1024;
/// A decoded NIL_EXT-equivalent: array tag, zero count, zero body bytes.
const EMPTY_ARRAY: [u8; 9] = [5, 0, 0, 0, 0, 0, 0, 0, 0];

struct Parser<'a, 'o> {
    bytes: &'a [u8],
    index: usize,
    out: &'o mut Vec<u8>,
}

type Parsed = Option<()>;

pub fn parse(bytes: &[u8], out: &mut Vec<u8>) -> bool {
    let mut parser = Parser { bytes, index: 0, out };
    let ok = (|| {
        if parser.byte()? != 131 {
            return None;
        }
        parser.term(0)?;
        (parser.index == bytes.len()).then_some(())
    })();
    ok.is_some()
}

impl<'a> Parser<'a, '_> {
    fn byte(&mut self) -> Option<u8> {
        let b = *self.bytes.get(self.index)?;
        self.index += 1;
        Some(b)
    }

    fn take(&mut self, count: usize) -> Option<&'a [u8]> {
        let end = self.index.checked_add(count)?;
        let slice = self.bytes.get(self.index..end)?;
        self.index = end;
        Some(slice)
    }

    fn u16(&mut self) -> Option<u16> {
        Some(u16::from_be_bytes(self.take(2)?.try_into().ok()?))
    }

    fn u32(&mut self) -> Option<u32> {
        Some(u32::from_be_bytes(self.take(4)?.try_into().ok()?))
    }

    fn count(&mut self) -> Option<usize> {
        let value = self.u32()?;
        (value <= MAX_COUNT).then_some(value as usize)
    }

    fn remaining(&self) -> usize {
        self.bytes.len() - self.index
    }

    fn put_len(&mut self, len: usize) {
        self.out.extend_from_slice(&(len as u32).to_le_bytes());
    }

    fn put_str(&mut self, s: &str) {
        self.put_len(s.len());
        self.out.extend_from_slice(s.as_bytes());
    }

    fn text(&mut self, len: usize) -> Option<&'a str> {
        std::str::from_utf8(self.take(len)?).ok()
    }

    fn atom(&mut self, len: usize) -> Parsed {
        match self.text(len)? {
            "true" => self.out.push(2),
            "false" => self.out.push(1),
            "nil" | "null" | "undefined" => self.out.push(0),
            s => {
                self.out.push(4);
                self.put_str(s);
            }
        }
        Some(())
    }

    fn number(&mut self, value: f64) {
        self.out.push(3);
        self.out.extend_from_slice(&value.to_le_bytes());
    }

    /// Reads a SMALL_BIG/LARGE_BIG body: sign, then up to 8 little-endian magnitude bytes.
    fn big(&mut self, count: usize) -> Option<(u8, u64)> {
        let sign = self.byte()?;
        if sign > 1 || count > 8 {
            return None;
        }
        let magnitude = self.take(count)?.iter().enumerate().fold(0u64, |m, (i, b)| m | (*b as u64) << (i * 8));
        Some((sign, magnitude))
    }

    fn term(&mut self, depth: usize) -> Parsed {
        if depth > MAX_DEPTH {
            return None;
        }
        let tag = self.byte()?;
        match tag {
            70 => {
                let bits = u64::from_be_bytes(self.take(8)?.try_into().ok()?);
                self.number(f64::from_bits(bits));
            }
            97 => {
                let b = self.byte()?;
                self.number(b as f64);
            }
            98 => {
                let v = self.u32()? as i32;
                self.number(v as f64);
            }
            99 => {
                let raw = self.take(31)?;
                let text = std::str::from_utf8(raw).ok()?;
                let value = text.split('\0').next()?.trim().parse::<f64>().ok()?;
                self.number(value);
            }
            110 | 111 => {
                let count = if tag == 110 { self.byte()? as usize } else { self.count()? };
                let (sign, magnitude) = self.big(count)?;
                if magnitude > MAX_EXACT {
                    self.out.push(4);
                    let text = if sign == 1 { format!("-{magnitude}") } else { magnitude.to_string() };
                    self.put_str(&text);
                } else {
                    self.number(if sign == 0 { magnitude as f64 } else { -(magnitude as f64) });
                }
            }
            100 | 118 => {
                let len = self.u16()? as usize;
                self.atom(len)?;
            }
            115 | 119 => {
                let len = self.byte()? as usize;
                self.atom(len)?;
            }
            109 => {
                let len = self.count()?;
                let s = self.text(len)?;
                self.out.push(4);
                self.put_str(s);
            }
            107 => {
                // STRING_EXT: an optimized list of bytes, not text.
                let len = self.u16()? as usize;
                let bytes = self.take(len)?.to_vec();
                let at = self.open(5);
                for b in bytes {
                    self.number(b as f64);
                }
                self.close(at, len);
            }
            104 => {
                let count = self.byte()? as usize;
                self.sequence(count, depth)?;
            }
            105 => {
                let count = self.count()?;
                self.sequence(count, depth)?;
            }
            106 => self.out.extend_from_slice(&EMPTY_ARRAY),
            108 => {
                let count = self.count()?;
                if count > self.remaining().saturating_sub(1) {
                    return None;
                }
                self.sequence(count, depth)?;
                let tail = self.out.len();
                self.term(depth + 1)?;
                if self.out[tail..] != EMPTY_ARRAY {
                    return None;
                }
                self.out.truncate(tail);
            }
            116 => {
                let count = self.count()?;
                if count > self.remaining() / 2 {
                    return None;
                }
                let at = self.open(6);
                for _ in 0..count {
                    self.key(depth + 1)?;
                    self.term(depth + 1)?;
                }
                self.close(at, count);
            }
            _ => return None,
        }
        Some(())
    }

    /// Opens a container: tag, then a count and body size patched by `close`. Returns where to patch.
    fn open(&mut self, tag: u8) -> usize {
        self.out.push(tag);
        let at = self.out.len();
        self.out.extend_from_slice(&[0; 8]);
        at
    }

    fn close(&mut self, at: usize, count: usize) {
        let size = self.out.len() - at - 8;
        self.out[at..at + 4].copy_from_slice(&(count as u32).to_le_bytes());
        self.out[at + 4..at + 8].copy_from_slice(&(size as u32).to_le_bytes());
    }

    /// `count` terms behind one array header.
    fn sequence(&mut self, count: usize, depth: usize) -> Parsed {
        if count > self.remaining() {
            return None;
        }
        let at = self.open(5);
        for _ in 0..count {
            self.term(depth + 1)?;
        }
        self.close(at, count);
        Some(())
    }

    /// Map keys: text, atoms, and integers as decimal text. Float keys are left to Swift (`None`).
    fn key(&mut self, depth: usize) -> Parsed {
        if depth > MAX_DEPTH {
            return None;
        }
        let tag = self.byte()?;
        match tag {
            100 | 118 => {
                let len = self.u16()? as usize;
                self.atom_key(len)
            }
            115 | 119 => {
                let len = self.byte()? as usize;
                self.atom_key(len)
            }
            107 => {
                let len = self.u16()? as usize;
                let s = self.text(len)?;
                self.put_str(s);
                Some(())
            }
            109 => {
                let len = self.count()?;
                let s = self.text(len)?;
                self.put_str(s);
                Some(())
            }
            97 => {
                let b = self.byte()?;
                self.put_str(&b.to_string());
                Some(())
            }
            98 => {
                let v = self.u32()? as i32;
                self.put_str(&v.to_string());
                Some(())
            }
            110 | 111 => {
                let count = if tag == 110 { self.byte()? as usize } else { self.count()? };
                let (sign, magnitude) = self.big(count)?;
                let text = if sign == 1 && magnitude != 0 { format!("-{magnitude}") } else { magnitude.to_string() };
                self.put_str(&text);
                Some(())
            }
            _ => None,
        }
    }

    fn atom_key(&mut self, len: usize) -> Parsed {
        let s = self.text(len)?;
        self.put_str(if matches!(s, "nil" | "null" | "undefined") { "null" } else { s });
        Some(())
    }
}
