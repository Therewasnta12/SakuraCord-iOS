//! Scalar floating-point and the Advanced SIMD subset compilers emit for integer code.

use crate::a64::{Cpu, bits, sext};

fn lane(value: u128, index: u32, esize: u32) -> u64 {
    ((value >> (index * esize)) as u64) & mask(esize)
}
fn set_lane(value: &mut u128, index: u32, esize: u32, lane: u64) {
    let shift = index * esize;
    *value = (*value & !((mask(esize) as u128) << shift)) | (((lane & mask(esize)) as u128) << shift);
}
fn mask(esize: u32) -> u64 {
    if esize >= 64 { u64::MAX } else { (1u64 << esize) - 1 }
}
fn low(value: u128, q: bool) -> u128 {
    if q { value } else { value as u64 as u128 }
}

/// AdvSIMDExpandImm for the 64-bit pattern.
fn expand_imm(op: u32, cmode: u32, imm8: u64) -> Option<u64> {
    let rep = |value: u64, size: u32| (0..64 / size).fold(0u64, |acc, i| acc | value << (i * size));
    Some(match cmode >> 1 {
        0..=3 => rep(imm8 << (8 * (cmode >> 1)), 32),
        4 | 5 => rep(imm8 << (8 * ((cmode >> 1) & 1)), 16),
        6 => rep(if cmode & 1 == 0 { (imm8 << 8) | 0xFF } else { (imm8 << 16) | 0xFFFF }, 32),
        _ => match (cmode & 1, op) {
            (0, 0) => rep(imm8, 8),
            (0, _) => (0..8).fold(0u64, |acc, i| if imm8 >> i & 1 == 1 { acc | 0xFF << (i * 8) } else { acc }),
            (_, 0) => {
                let (sign, b6) = (imm8 >> 7, imm8 >> 6 & 1);
                let single = sign << 31 | (b6 ^ 1) << 30 | (if b6 == 1 { 0x1F } else { 0 }) << 25 | (imm8 & 0x3F) << 19;
                rep(single, 32)
            }
            _ => {
                let (sign, b6) = (imm8 >> 7, imm8 >> 6 & 1);
                sign << 63 | (b6 ^ 1) << 62 | (if b6 == 1 { 0xFF } else { 0 }) << 54 | (imm8 & 0x3F) << 48
            }
        },
    })
}

fn round_to_int(value: f64, mode: u32) -> f64 {
    match mode {
        0 => value.round_ties_even(),
        1 => value.ceil(),
        2 => value.floor(),
        3 => value.trunc(),
        _ => value.round(),
    }
}

impl Cpu {
    fn fp(&self, reg: u32, double: bool) -> f64 {
        let raw = self.v[reg as usize];
        if double { f64::from_bits(raw as u64) } else { f32::from_bits(raw as u32) as f64 }
    }
    fn set_fp(&mut self, reg: u32, value: f64, double: bool) {
        self.v[reg as usize] = if double { value.to_bits() as u128 } else { (value as f32).to_bits() as u128 };
    }
    fn fp_flags(&mut self, a: f64, b: f64) {
        self.nzcv = match a.partial_cmp(&b) {
            Some(std::cmp::Ordering::Equal) => 0b0110,
            Some(std::cmp::Ordering::Less) => 0b1000,
            Some(std::cmp::Ordering::Greater) => 0b0010,
            None => 0b0011,
        };
    }

    pub(crate) fn simd_fp(&mut self, insn: u32) -> bool {
        let (rd, rn, rm) = (bits(insn, 4, 0), bits(insn, 9, 5), bits(insn, 20, 16));
        if bits(insn, 30, 24) & 0b101_1111 == 0b001_1110 && bits(insn, 28, 28) == 1 {
            return self.scalar_fp(insn);
        }
        if bits(insn, 31, 24) == 0b0001_1111 {
            // FMADD family.
            let double = match bits(insn, 23, 22) {
                0 => false,
                1 => true,
                _ => return false,
            };
            let (a, n, m) = (self.fp(bits(insn, 14, 10), double), self.fp(rn, double), self.fp(rm, double));
            let fused = |x: f64, y: f64, z: f64| if double { x.mul_add(y, z) } else { (x as f32).mul_add(y as f32, z as f32) as f64 };
            let result = match (bits(insn, 21, 21), bits(insn, 15, 15)) {
                (0, 0) => fused(n, m, a),
                (0, _) => fused(-n, m, a),
                (_, 0) => fused(-n, m, -a),
                _ => fused(n, m, -a),
            };
            self.set_fp(rd, result, double);
            return true;
        }
        if bits(insn, 31, 31) == 1 || bits(insn, 27, 25) != 0b111 {
            return false;
        }
        let scalar = bits(insn, 28, 28) == 1;
        let q = bits(insn, 30, 30) == 1 || scalar;
        let u = bits(insn, 29, 29) == 1;
        let size = bits(insn, 23, 22);
        if scalar && bits(insn, 30, 30) == 0 {
            return false;
        }
        if bits(insn, 24, 24) == 0 {
            if bits(insn, 21, 21) == 0 {
                if bits(insn, 15, 15) != 0 {
                    return false;
                }
                if bits(insn, 10, 10) == 1 && size == 0 {
                    return self.simd_copy(insn, scalar);
                }
                if scalar {
                    return false;
                }
                return self.simd_permute(insn);
            }
            if bits(insn, 10, 10) == 1 {
                return self.simd_three_same(insn, scalar);
            }
            if bits(insn, 11, 10) == 0b10 && bits(insn, 20, 17) == 0 {
                return self.simd_two_reg(insn, scalar);
            }
            if bits(insn, 11, 10) == 0b10 && bits(insn, 20, 17) == 0b1000 {
                if !scalar {
                    return self.simd_across(insn);
                }
                // Scalar ADDP: the sum of a register's two 64-bit lanes.
                if u || size != 3 || bits(insn, 16, 12) != 0b11011 {
                    return false;
                }
                let a = self.v[rn as usize];
                self.v[rd as usize] = (a as u64).wrapping_add((a >> 64) as u64) as u128;
                return true;
            }
            if bits(insn, 11, 10) == 0 && !scalar {
                return self.simd_three_different(insn);
            }
            return false;
        }
        if bits(insn, 10, 10) != 1 || bits(insn, 23, 23) != 0 {
            return false;
        }
        if bits(insn, 22, 19) == 0 {
            if scalar {
                return false;
            }
            // Modified immediate: MOVI, MVNI, ORR, BIC, FMOV.
            let (op, cmode) = (u as u32, bits(insn, 15, 12));
            if bits(insn, 11, 11) != 0 {
                return false;
            }
            let imm8 = ((bits(insn, 18, 16) << 5) | bits(insn, 9, 5)) as u64;
            let Some(imm64) = expand_imm(op, cmode, imm8) else { return false };
            if cmode == 15 && op == 1 && !q {
                return false;
            }
            let imm = low(imm64 as u128 | (imm64 as u128) << 64, q);
            let old = self.v[rd as usize];
            let bitwise = cmode & 1 == 1 && cmode < 12;
            self.v[rd as usize] = low(
                match (op, bitwise) {
                    (0, false) => imm,
                    (0, true) => old | imm,
                    (_, false) if cmode < 14 => !imm,
                    (_, false) => imm,
                    (_, true) => old & !imm,
                },
                q,
            );
            return true;
        }
        self.simd_shift_imm(insn, scalar)
    }

    fn scalar_fp(&mut self, insn: u32) -> bool {
        let (rd, rn, rm) = (bits(insn, 4, 0), bits(insn, 9, 5), bits(insn, 20, 16));
        let ty = bits(insn, 23, 22);
        if bits(insn, 29, 29) != 0 || bits(insn, 24, 24) != 0 || bits(insn, 21, 21) != 1 {
            return false;
        }
        let sf = insn >> 31 != 0;
        if bits(insn, 15, 10) == 0 {
            let (rmode, opcode) = (bits(insn, 20, 19), bits(insn, 18, 16));
            if ty == 2 {
                // FMOV between X and the top half of V.
                if !sf || rmode != 1 {
                    return false;
                }
                match opcode {
                    6 => self.set(rd, (self.v[rn as usize] >> 64) as u64, true),
                    7 => self.v[rd as usize] = (self.v[rd as usize] as u64 as u128) | (self.xr(rn) as u128) << 64,
                    _ => return false,
                }
                return true;
            }
            if ty > 1 {
                return false;
            }
            let double = ty == 1;
            match (rmode, opcode) {
                (0, 2) => {
                    let value = if sf { self.xr(rn) as i64 as f64 } else { self.xr(rn) as u32 as i32 as f64 };
                    let value = if !double && sf { self.xr(rn) as i64 as f32 as f64 } else { value };
                    self.set_fp(rd, value, double);
                }
                (0, 3) => {
                    let value = if sf { self.xr(rn) as f64 } else { self.xr(rn) as u32 as f64 };
                    let value = if !double && sf { self.xr(rn) as f32 as f64 } else { value };
                    self.set_fp(rd, value, double);
                }
                (0, 6) if sf == double => {
                    let raw = self.v[rn as usize] as u64;
                    self.set(rd, if double { raw } else { raw as u32 as u64 }, true);
                }
                (0, 7) if sf == double => self.v[rd as usize] = if double { self.xr(rn) as u128 } else { self.xr(rn) as u32 as u128 },
                (_, 0 | 1) | (0, 4 | 5) => {
                    let rounded = round_to_int(self.fp(rn, double), if opcode >= 4 { 4 } else { rmode });
                    // Rust float-to-int casts saturate and map NaN to 0, as FCVT* does.
                    let result = match (opcode & 1 == 0, sf) {
                        (true, true) => rounded as i64 as u64,
                        (true, false) => rounded as i32 as u32 as u64,
                        (false, true) => rounded as u64,
                        (false, false) => rounded as u32 as u64,
                    };
                    self.set(rd, result, sf);
                }
                _ => return false,
            }
            return true;
        }
        if sf || ty > 1 {
            return false;
        }
        let double = ty == 1;
        let (a, b) = (self.fp(rn, double), self.fp(rm, double));
        if bits(insn, 14, 10) == 0b10000 {
            let opcode = bits(insn, 20, 15);
            let narrow = |value: f64| if double { value } else { value as f32 as f64 };
            match opcode {
                0 => self.v[rd as usize] = self.v[rn as usize] & if double { u64::MAX as u128 } else { u32::MAX as u128 },
                1 => self.set_fp(rd, a.abs(), double),
                2 => self.set_fp(rd, -a, double),
                3 => self.set_fp(rd, narrow(if double { a.sqrt() } else { (a as f32).sqrt() as f64 }), double),
                4 if double => self.set_fp(rd, a, false),
                5 if !double => self.set_fp(rd, a, true),
                8..=12 => self.set_fp(rd, round_to_int(a, opcode - 8), double),
                14 | 15 => self.set_fp(rd, a.round_ties_even(), double),
                _ => return false,
            }
        } else if bits(insn, 13, 10) == 0b1000 {
            if bits(insn, 15, 14) != 0 || bits(insn, 2, 0) != 0 {
                return false;
            }
            let b = if bits(insn, 3, 3) == 1 { 0.0 } else { b };
            self.fp_flags(a, b);
        } else if bits(insn, 12, 10) == 0b100 {
            if bits(insn, 9, 5) != 0 {
                return false;
            }
            let imm8 = bits(insn, 20, 13) as u64;
            let (sign, b6) = (imm8 >> 7, imm8 >> 6 & 1);
            let raw = sign << 63 | (b6 ^ 1) << 62 | (if b6 == 1 { 0xFF } else { 0 }) << 54 | (imm8 & 0x3F) << 48;
            self.set_fp(rd, f64::from_bits(raw), double);
        } else {
            match bits(insn, 11, 10) {
                0b01 => {
                    if self.cond(bits(insn, 15, 12)) { self.fp_flags(a, b) } else { self.nzcv = bits(insn, 3, 0) }
                }
                0b10 => {
                    let single = |f: fn(f32, f32) -> f32| f(a as f32, b as f32) as f64;
                    let result = match (bits(insn, 15, 12), double) {
                        (0, true) => a * b,
                        (0, false) => single(|x, y| x * y),
                        (1, true) => a / b,
                        (1, false) => single(|x, y| x / y),
                        (2, true) => a + b,
                        (2, false) => single(|x, y| x + y),
                        (3, true) => a - b,
                        (3, false) => single(|x, y| x - y),
                        (4, _) | (5, _) if a.is_nan() || b.is_nan() => a + b,
                        // Equal operands are the two zeros: max prefers +0, min prefers -0.
                        (4 | 6, _) => if a == b { if a.is_sign_positive() { a } else { b } } else { a.max(b) },
                        (5 | 7, _) => if a == b { if a.is_sign_negative() { a } else { b } } else { a.min(b) },
                        (8, true) => -(a * b),
                        (8, false) => -single(|x, y| x * y),
                        _ => return false,
                    };
                    self.set_fp(rd, result, double);
                }
                0b11 => {
                    let pick = if self.cond(bits(insn, 15, 12)) { rn } else { rm };
                    self.v[rd as usize] = self.v[pick as usize] & if double { u64::MAX as u128 } else { u32::MAX as u128 };
                }
                _ => return false,
            }
        }
        true
    }

    fn simd_copy(&mut self, insn: u32, scalar: bool) -> bool {
        let (rd, rn) = (bits(insn, 4, 0), bits(insn, 9, 5));
        let (imm5, imm4) = (bits(insn, 20, 16), bits(insn, 14, 11));
        let q = bits(insn, 30, 30) == 1;
        if imm5 & 0xF == 0 {
            return false;
        }
        let size = imm5.trailing_zeros();
        let esize = 8 << size;
        let index = imm5 >> (size + 1);
        if bits(insn, 29, 29) == 1 {
            if scalar || !q {
                return false;
            }
            // INS element.
            let value = lane(self.v[rn as usize], imm4 >> size, esize);
            set_lane(&mut self.v[rd as usize], index, esize, value);
            return true;
        }
        if scalar {
            if imm4 != 0 {
                return false;
            }
            self.v[rd as usize] = lane(self.v[rn as usize], index, esize) as u128;
            return true;
        }
        match imm4 {
            0 | 1 => {
                let value = if imm4 == 0 { lane(self.v[rn as usize], index, esize) } else { self.xr(rn) };
                if size == 3 && !q {
                    return false;
                }
                let mut out = 0u128;
                for i in 0..(if q { 128 } else { 64 }) / esize {
                    set_lane(&mut out, i, esize, value);
                }
                self.v[rd as usize] = out;
            }
            3 if q => {
                let value = self.xr(rn);
                set_lane(&mut self.v[rd as usize], index, esize, value);
            }
            5 => {
                if size > 2 || (size == 2 && !q) {
                    return false;
                }
                let value = sext(lane(self.v[rn as usize], index, esize), esize) as u64;
                self.set(rd, value, q);
            }
            7 => {
                if (size == 3) != q {
                    return false;
                }
                self.set(rd, lane(self.v[rn as usize], index, esize), true);
            }
            _ => return false,
        }
        true
    }

    fn simd_permute(&mut self, insn: u32) -> bool {
        let (rd, rn, rm) = (bits(insn, 4, 0), bits(insn, 9, 5), bits(insn, 20, 16));
        let q = bits(insn, 30, 30) == 1;
        let (a, b) = (low(self.v[rn as usize], q), low(self.v[rm as usize], q));
        let bytes = if q { 16 } else { 8 };
        if bits(insn, 29, 29) == 1 {
            // EXT.
            if bits(insn, 23, 22) != 0 || bits(insn, 10, 10) != 0 {
                return false;
            }
            let position = bits(insn, 14, 11);
            if !q && position > 7 {
                return false;
            }
            let mut out = 0u128;
            for i in 0..bytes {
                let source = i + position;
                let byte = if source < bytes { lane(a, source, 8) } else { lane(b, source - bytes, 8) };
                set_lane(&mut out, i, 8, byte);
            }
            self.v[rd as usize] = out;
            return true;
        }
        if bits(insn, 11, 10) == 0 {
            // TBL / TBX over 1 to 4 consecutive table registers.
            if bits(insn, 23, 22) != 0 {
                return false;
            }
            let (count, extend) = (bits(insn, 14, 13) + 1, bits(insn, 12, 12) == 1);
            let mut out = if extend { low(self.v[rd as usize], q) } else { 0 };
            for i in 0..bytes {
                let index = lane(b, i, 8) as u32;
                if index < 16 * count {
                    let table = self.v[((rn + index / 16) % 32) as usize];
                    set_lane(&mut out, i, 8, lane(table, index % 16, 8));
                }
            }
            self.v[rd as usize] = out;
            return true;
        }
        if bits(insn, 11, 10) != 0b10 {
            return false;
        }
        let size = bits(insn, 23, 22);
        if size == 3 && !q {
            return false;
        }
        let esize = 8 << size;
        let lanes = bytes * 8 / esize;
        let (kind, part) = (bits(insn, 13, 12), bits(insn, 14, 14));
        let mut out = 0u128;
        for i in 0..lanes {
            let value = match kind {
                // UZP
                1 => {
                    let source = 2 * i + part;
                    if source < lanes { lane(a, source, esize) } else { lane(b, source - lanes, esize) }
                }
                // TRN
                2 => lane(if i % 2 == 0 { a } else { b }, (i & !1) + part, esize),
                // ZIP
                3 => lane(if i % 2 == 0 { a } else { b }, i / 2 + part * lanes / 2, esize),
                _ => return false,
            };
            set_lane(&mut out, i, esize, value);
        }
        self.v[rd as usize] = out;
        true
    }

    fn simd_three_same(&mut self, insn: u32, scalar: bool) -> bool {
        let (rd, rn, rm) = (bits(insn, 4, 0), bits(insn, 9, 5), bits(insn, 20, 16));
        let q = bits(insn, 30, 30) == 1;
        let (u, size, opcode) = (bits(insn, 29, 29) == 1, bits(insn, 23, 22), bits(insn, 15, 11));
        let (a, b) = (self.v[rn as usize], self.v[rm as usize]);
        if opcode == 0b00011 {
            if scalar {
                return false;
            }
            let d = self.v[rd as usize];
            let result = match (u, size) {
                (false, 0) => a & b,
                (false, 1) => a & !b,
                (false, 2) => a | b,
                (false, _) => a | !b,
                (true, 0) => a ^ b,
                (true, 1) => (d & a) | (!d & b),
                (true, 2) => (d & !b) | (a & b),
                (true, _) => (d & b) | (a & !b),
            };
            self.v[rd as usize] = low(result, q);
            return true;
        }
        if scalar && size != 3 {
            return false;
        }
        if size == 3 && !q {
            return false;
        }
        let esize = 8 << size;
        let lanes = if scalar { 1 } else { (if q { 128 } else { 64 }) / esize };
        let mut out = 0u128;
        let all = mask(esize);
        if opcode == 0b10111 {
            // ADDP: pairwise over the concatenation.
            if u || scalar {
                return false;
            }
            for i in 0..lanes {
                let (source, index) = if i < lanes / 2 { (a, 2 * i) } else { (b, 2 * i - lanes) };
                set_lane(&mut out, i, esize, lane(source, index, esize).wrapping_add(lane(source, index + 1, esize)));
            }
            self.v[rd as usize] = out;
            return true;
        }
        for i in 0..lanes {
            let (x, y) = (lane(a, i, esize), lane(b, i, esize));
            let (sx, sy) = (sext(x, esize), sext(y, esize));
            let flag = |condition: bool| if condition { all } else { 0 };
            let value = match (opcode, u) {
                (0b10000, false) => x.wrapping_add(y),
                (0b10000, true) => x.wrapping_sub(y),
                (0b00110, false) => flag(sx > sy),
                (0b00110, true) => flag(x > y),
                (0b00111, false) => flag(sx >= sy),
                (0b00111, true) => flag(x >= y),
                (0b10001, false) => flag(x & y != 0),
                (0b10001, true) => flag(x == y),
                (0b10011, false) if size != 3 => x.wrapping_mul(y),
                (0b10010, _) if size != 3 => {
                    let d = lane(self.v[rd as usize], i, esize);
                    if u { d.wrapping_sub(x.wrapping_mul(y)) } else { d.wrapping_add(x.wrapping_mul(y)) }
                }
                (0b01100, false) if size != 3 => sx.max(sy) as u64,
                (0b01100, true) if size != 3 => x.max(y),
                (0b01101, false) if size != 3 => sx.min(sy) as u64,
                (0b01101, true) if size != 3 => x.min(y),
                (0b01000, _) => {
                    let shift = y as u8 as i8 as i32;
                    if shift >= esize as i32 {
                        0
                    } else if shift >= 0 {
                        x << shift
                    } else if -shift >= esize as i32 {
                        if u || sx >= 0 { 0 } else { all }
                    } else if u {
                        x >> -shift
                    } else {
                        (sx >> -shift) as u64
                    }
                }
                _ => return false,
            };
            set_lane(&mut out, i, esize, value);
        }
        self.v[rd as usize] = out;
        true
    }

    fn simd_two_reg(&mut self, insn: u32, scalar: bool) -> bool {
        let (rd, rn) = (bits(insn, 4, 0), bits(insn, 9, 5));
        let q = bits(insn, 30, 30) == 1;
        let (u, size, opcode) = (bits(insn, 29, 29) == 1, bits(insn, 23, 22), bits(insn, 16, 12));
        let a = self.v[rn as usize];
        let esize = 8 << size;
        let width = if q { 128 } else { 64 };
        let lanes = if scalar { 1 } else { width / esize };
        let mut out = 0u128;
        if (opcode == 0b11101 && size < 2) || (opcode == 0b11011 && size >= 2) {
            // SCVTF / UCVTF and FCVTZS / FCVTZU on SIMD registers.
            let double = size & 1 == 1;
            let esize = if double { 64 } else { 32 };
            if double && !q {
                return false;
            }
            for i in 0..if scalar { 1 } else { width / esize } {
                let x = lane(a, i, esize);
                let value = match (opcode == 0b11101, double, u) {
                    (true, true, true) => (x as f64).to_bits(),
                    (true, true, false) => (x as i64 as f64).to_bits(),
                    (true, false, true) => (x as u32 as f32).to_bits() as u64,
                    (true, false, false) => (x as u32 as i32 as f32).to_bits() as u64,
                    (false, true, true) => f64::from_bits(x) as u64,
                    (false, true, false) => f64::from_bits(x) as i64 as u64,
                    (false, false, true) => f32::from_bits(x as u32) as u32 as u64,
                    (false, false, false) => f32::from_bits(x as u32) as i32 as u32 as u64,
                };
                set_lane(&mut out, i, esize, value);
            }
            self.v[rd as usize] = out;
            return true;
        }
        match (opcode, u) {
            (0b00000, _) | (0b00001, false) if !scalar => {
                // REV64, REV32, REV16: reverse elements inside each container.
                let container = match (opcode, u) {
                    (0, false) => 64,
                    (0, true) => 32,
                    _ => 16,
                };
                if esize >= container {
                    return false;
                }
                let per = container / esize;
                for i in 0..lanes {
                    let source = (i / per) * per + (per - 1 - i % per);
                    set_lane(&mut out, i, esize, lane(a, source, esize));
                }
            }
            (0b00101, false) if size == 0 && !scalar => {
                for i in 0..lanes {
                    set_lane(&mut out, i, 8, lane(a, i, 8).count_ones() as u64);
                }
            }
            (0b00101, true) if size == 0 && !scalar => out = low(!a, q),
            (0b00101, true) if size == 1 && !scalar => {
                for i in 0..width / 8 {
                    set_lane(&mut out, i, 8, (lane(a, i, 8) as u8).reverse_bits() as u64);
                }
            }
            (0b00100, _) if size != 3 && !scalar => {
                for i in 0..lanes {
                    let x = lane(a, i, esize);
                    let x = if u { x } else { (x ^ (sext(x, esize) >> 63) as u64) & mask(esize) };
                    let count = (x.leading_zeros() - (64 - esize)) as u64;
                    set_lane(&mut out, i, esize, if u { count } else { count - 1 });
                }
            }
            (0b00010, _) if size != 3 && !scalar => {
                // SADDLP / UADDLP.
                for i in 0..lanes / 2 {
                    let (x, y) = (lane(a, 2 * i, esize), lane(a, 2 * i + 1, esize));
                    let sum = if u { x + y } else { (sext(x, esize) + sext(y, esize)) as u64 };
                    set_lane(&mut out, i, esize * 2, sum);
                }
            }
            (0b10010, false) if size != 3 && !scalar => {
                // XTN.
                for i in 0..64 / esize {
                    set_lane(&mut out, i, esize, lane(a, i, esize * 2));
                }
                if q {
                    out = (self.v[rd as usize] as u64 as u128) | out << 64;
                }
            }
            (0b01000..=0b01011, _) => {
                if (scalar && size != 3) || (size == 3 && !q) {
                    return false;
                }
                for i in 0..lanes {
                    let x = sext(lane(a, i, esize), esize);
                    let flag = |condition: bool| if condition { mask(esize) } else { 0 };
                    let value = match (opcode, u) {
                        (0b01000, false) => flag(x > 0),
                        (0b01000, true) => flag(x >= 0),
                        (0b01001, false) => flag(x == 0),
                        (0b01001, true) => flag(x <= 0),
                        (0b01010, false) => flag(x < 0),
                        (0b01011, false) => x.wrapping_abs() as u64,
                        (0b01011, true) => x.wrapping_neg() as u64,
                        _ => return false,
                    };
                    set_lane(&mut out, i, esize, value);
                }
            }
            _ => return false,
        }
        self.v[rd as usize] = out;
        true
    }

    fn simd_across(&mut self, insn: u32) -> bool {
        let (rd, rn) = (bits(insn, 4, 0), bits(insn, 9, 5));
        let q = bits(insn, 30, 30) == 1;
        let (u, size, opcode) = (bits(insn, 29, 29) == 1, bits(insn, 23, 22), bits(insn, 16, 12));
        let esize = 8 << size;
        let lanes = (if q { 128 } else { 64 }) / esize;
        if size == 3 || (size == 2 && !q) {
            return false;
        }
        let a = self.v[rn as usize];
        let values = (0..lanes).map(|i| lane(a, i, esize));
        let signed = (0..lanes).map(|i| sext(lane(a, i, esize), esize));
        let result = match (opcode, u) {
            (0b11011, false) => values.fold(0u64, u64::wrapping_add) & mask(esize),
            (0b00011, true) => values.sum::<u64>() & mask(esize * 2),
            (0b00011, false) => (signed.sum::<i64>() as u64) & mask(esize * 2),
            (0b01010, true) => values.max().unwrap_or(0),
            (0b01010, false) => signed.max().unwrap_or(0) as u64 & mask(esize),
            (0b11010, true) => values.min().unwrap_or(0),
            (0b11010, false) => signed.min().unwrap_or(0) as u64 & mask(esize),
            _ => return false,
        };
        self.v[rd as usize] = result as u128;
        true
    }

    fn simd_three_different(&mut self, insn: u32) -> bool {
        let (rd, rn, rm) = (bits(insn, 4, 0), bits(insn, 9, 5), bits(insn, 20, 16));
        let upper = bits(insn, 30, 30);
        let (u, size, opcode) = (bits(insn, 29, 29) == 1, bits(insn, 23, 22), bits(insn, 15, 12));
        if size == 3 {
            return false;
        }
        let esize = 8 << size;
        let lanes = 64 / esize;
        let (a, b) = ((self.v[rn as usize] >> (64 * upper)) as u64 as u128, (self.v[rm as usize] >> (64 * upper)) as u64 as u128);
        let mut out = 0u128;
        for i in 0..lanes {
            let (x, y) = (lane(a, i, esize), lane(b, i, esize));
            let (x, y) = if u { (x, y) } else { (sext(x, esize) as u64, sext(y, esize) as u64) };
            let d = lane(self.v[rd as usize], i, esize * 2);
            let value = match opcode {
                0b0000 => x.wrapping_add(y),
                0b0010 => x.wrapping_sub(y),
                0b1100 => x.wrapping_mul(y),
                0b1000 => d.wrapping_add(x.wrapping_mul(y)),
                0b1010 => d.wrapping_sub(x.wrapping_mul(y)),
                _ => return false,
            };
            set_lane(&mut out, i, esize * 2, value);
        }
        self.v[rd as usize] = out;
        true
    }

    fn simd_shift_imm(&mut self, insn: u32, scalar: bool) -> bool {
        let (rd, rn) = (bits(insn, 4, 0), bits(insn, 9, 5));
        let q = bits(insn, 30, 30) == 1;
        let (u, immh, opcode) = (bits(insn, 29, 29) == 1, bits(insn, 22, 19), bits(insn, 15, 11));
        let immhb = bits(insn, 22, 16);
        let size = 31 - immh.leading_zeros();
        let esize = 8 << size;
        if (scalar && size != 3) || (size == 3 && !q) {
            return false;
        }
        let a = self.v[rn as usize];
        let lanes = if scalar { 1 } else { (if q { 128 } else { 64 }) / esize };
        let right = 2 * esize - immhb;
        let left = immhb - esize;
        let mut out = 0u128;
        match opcode {
            0b00000 | 0b00010 => {
                // SSHR / USHR, and the accumulating SSRA / USRA.
                for i in 0..lanes {
                    let x = lane(a, i, esize);
                    let shifted = if right >= esize {
                        if u || sext(x, esize) >= 0 { 0 } else { mask(esize) }
                    } else if u {
                        x >> right
                    } else {
                        (sext(x, esize) >> right) as u64
                    };
                    let base = if opcode == 2 { lane(self.v[rd as usize], i, esize) } else { 0 };
                    set_lane(&mut out, i, esize, base.wrapping_add(shifted));
                }
            }
            0b01010 if !u => {
                for i in 0..lanes {
                    set_lane(&mut out, i, esize, lane(a, i, esize) << left);
                }
            }
            0b10100 if !scalar && size != 3 => {
                // SSHLL / USHLL from the low or high half.
                let half = (a >> (64 * bits(insn, 30, 30))) as u64 as u128;
                for i in 0..64 / esize {
                    let x = lane(half, i, esize);
                    let x = if u { x } else { sext(x, esize) as u64 };
                    set_lane(&mut out, i, esize * 2, x << left);
                }
            }
            0b10000 if !u && !scalar && size != 3 => {
                // SHRN: immh sizes the narrow result; the source lanes are twice as wide.
                for i in 0..64 / esize {
                    set_lane(&mut out, i, esize, lane(a, i, esize * 2) >> right);
                }
                if q {
                    out = (self.v[rd as usize] as u64 as u128) | out << 64;
                }
            }
            _ => return false,
        }
        self.v[rd as usize] = out;
        true
    }

    /// LD1/ST1..LD4/ST4 on whole registers and single lanes, and LD1R..LD4R.
    pub(crate) fn simd_struct(&mut self, insn: u32) -> bool {
        let (rt, rn, rm) = (bits(insn, 4, 0), bits(insn, 9, 5), bits(insn, 20, 16));
        let q = bits(insn, 30, 30) == 1;
        let load = bits(insn, 22, 22) == 1;
        let post = bits(insn, 23, 23) == 1;
        let size = bits(insn, 11, 10);
        let base = self.xsp(rn);
        let total;
        if bits(insn, 24, 24) == 0 {
            if bits(insn, 21, 21) != 0 || (!post && rm != 0) {
                return false;
            }
            let (repeat, elements) = match bits(insn, 15, 12) {
                0b0000 => (1, 4),
                0b0010 => (4, 1),
                0b0100 => (1, 3),
                0b0110 => (3, 1),
                0b0111 => (1, 1),
                0b1000 => (1, 2),
                0b1010 => (2, 1),
                _ => return false,
            };
            let ebytes = 1u64 << size;
            let lanes = (if q { 16 } else { 8 }) / ebytes as u32;
            let mut addr = base;
            for r in 0..repeat {
                for e in 0..lanes {
                    for s in 0..elements {
                        let reg = ((rt + r + s) % 32) as usize;
                        unsafe {
                            if load {
                                let mut bytes = [0u8; 8];
                                std::ptr::copy_nonoverlapping(addr as *const u8, bytes.as_mut_ptr(), ebytes as usize);
                                if e == 0 {
                                    self.v[reg] = 0;
                                }
                                set_lane(&mut self.v[reg], e, 8 << size, u64::from_le_bytes(bytes));
                            } else {
                                let bytes = lane(self.v[reg], e, 8 << size).to_le_bytes();
                                std::ptr::copy_nonoverlapping(bytes.as_ptr(), addr as *mut u8, ebytes as usize);
                            }
                        }
                        addr += ebytes;
                    }
                }
            }
            total = addr - base;
        } else {
            // Single structure: LD1..LD4 / ST1..ST4 to one lane, and LD1R..LD4R.
            if !post && rm != 0 {
                return false;
            }
            let opcode = bits(insn, 15, 13);
            let s_bit = bits(insn, 12, 12);
            let selem = ((opcode & 1) << 1 | bits(insn, 21, 21)) + 1;
            let (scale, index) = match opcode >> 1 {
                0 => (0, (q as u32) << 3 | s_bit << 2 | size),
                1 if size & 1 == 0 => (1, (q as u32) << 2 | s_bit << 1 | size >> 1),
                2 if size == 0 => (2, (q as u32) << 1 | s_bit),
                2 if size == 1 && s_bit == 0 => (3, q as u32),
                3 if load && s_bit == 0 => (size, 0),
                _ => return false,
            };
            let replicate = opcode >> 1 == 3;
            let (esize, ebytes) = (8 << scale, 1u64 << scale);
            let mut addr = base;
            for s in 0..selem {
                let reg = ((rt + s) % 32) as usize;
                unsafe {
                    if load {
                        let mut bytes = [0u8; 8];
                        std::ptr::copy_nonoverlapping(addr as *const u8, bytes.as_mut_ptr(), ebytes as usize);
                        let value = u64::from_le_bytes(bytes);
                        if replicate {
                            let mut out = 0u128;
                            for i in 0..(if q { 128 } else { 64 }) / esize {
                                set_lane(&mut out, i, esize, value);
                            }
                            self.v[reg] = out;
                        } else {
                            // A lane load leaves the register's other lanes as they were.
                            set_lane(&mut self.v[reg], index, esize, value);
                        }
                    } else {
                        let bytes = lane(self.v[reg], index, esize).to_le_bytes();
                        std::ptr::copy_nonoverlapping(bytes.as_ptr(), addr as *mut u8, ebytes as usize);
                    }
                }
                addr += ebytes;
            }
            total = addr - base;
        }
        if post {
            let step = if rm == 31 { total } else { self.xr(rm) };
            if rn == 31 { self.sp = base.wrapping_add(step) } else { self.x[rn as usize] = base.wrapping_add(step) }
        }
        true
    }
}
