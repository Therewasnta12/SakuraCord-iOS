//! AArch64 user-mode interpreter. Guest addresses are host addresses, so guest code must be trusted to stay
//! inside memory the loader and hooks hand it.

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Trap {
    /// An instruction this interpreter does not implement: (pc, encoding).
    Unsupported(u64, u32),
    /// SVC, BRK and friends.
    Exception(u64, u32),
}

pub struct Cpu {
    pub x: [u64; 31],
    pub sp: u64,
    pub pc: u64,
    /// N Z C V in bits 3..0.
    pub nzcv: u32,
    pub v: [u128; 32],
    pub tpidr: u64,
    pub fpcr: u64,
    pub fpsr: u64,
}

pub(crate) unsafe fn rd<T: Copy>(addr: u64) -> T {
    unsafe { (addr as *const T).read_unaligned() }
}
pub(crate) unsafe fn wr<T: Copy>(addr: u64, value: T) {
    unsafe { (addr as *mut T).write_unaligned(value) }
}

pub(crate) fn bits(insn: u32, hi: u32, lo: u32) -> u32 {
    (insn >> lo) & ((1u32 << (hi - lo + 1)) - 1)
}
pub(crate) fn sext(value: u64, width: u32) -> i64 {
    ((value << (64 - width)) as i64) >> (64 - width)
}
fn ones(n: u32) -> u64 {
    if n >= 64 { u64::MAX } else { (1u64 << n) - 1 }
}
fn ror(value: u64, amount: u32, size: u32) -> u64 {
    let value = value & ones(size);
    if amount == 0 { value } else { ((value >> amount) | (value << (size - amount))) & ones(size) }
}

/// ARM's DecodeBitMasks: (wmask, tmask), or None for a reserved encoding.
fn bit_masks(n: u32, imms: u32, immr: u32, immediate: bool) -> Option<(u64, u64)> {
    let combined = (n << 6) | (!imms & 0x3F);
    if combined == 0 {
        return None;
    }
    let len = 31 - combined.leading_zeros();
    if len < 1 {
        return None;
    }
    let levels = (1u32 << len) - 1;
    if immediate && (imms & levels) == levels {
        return None;
    }
    let s = imms & levels;
    let r = immr & levels;
    let diff = s.wrapping_sub(r) & levels;
    let esize = 1u32 << len;
    let replicate = |element: u64| {
        let mut out = 0u64;
        let mut shift = 0;
        while shift < 64 {
            out |= element << shift;
            shift += esize;
        }
        out
    };
    Some((replicate(ror(ones(s + 1), r, esize)), replicate(ones(diff + 1))))
}

impl Cpu {
    pub fn new() -> Self {
        Cpu { x: [0; 31], sp: 0, pc: 0, nzcv: 0, v: [0; 32], tpidr: 0, fpcr: 0, fpsr: 0 }
    }

    pub(crate) fn xr(&self, n: u32) -> u64 {
        if n == 31 { 0 } else { self.x[n as usize] }
    }
    pub(crate) fn xsp(&self, n: u32) -> u64 {
        if n == 31 { self.sp } else { self.x[n as usize] }
    }
    pub(crate) fn set(&mut self, n: u32, value: u64, sf: bool) {
        if n != 31 {
            self.x[n as usize] = if sf { value } else { value as u32 as u64 };
        }
    }
    fn set_sp(&mut self, n: u32, value: u64, sf: bool) {
        let value = if sf { value } else { value as u32 as u64 };
        if n == 31 { self.sp = value } else { self.x[n as usize] = value }
    }

    pub(crate) fn cond(&self, cond: u32) -> bool {
        let (n, z, c, v) = (self.nzcv & 8 != 0, self.nzcv & 4 != 0, self.nzcv & 2 != 0, self.nzcv & 1 != 0);
        let base = match cond >> 1 {
            0 => z,
            1 => c,
            2 => n,
            3 => v,
            4 => c && !z,
            5 => n == v,
            6 => n == v && !z,
            _ => true,
        };
        if cond & 1 == 1 && cond != 15 { !base } else { base }
    }

    fn add_carry(&mut self, a: u64, b: u64, carry: bool, sf: bool, set_flags: bool) -> u64 {
        let (result, c, v) = if sf {
            let wide = a as u128 + b as u128 + carry as u128;
            let result = wide as u64;
            (result, wide >> 64 != 0, ((a ^ result) & (b ^ result)) >> 63 != 0)
        } else {
            let (a, b) = (a as u32, b as u32);
            let wide = a as u64 + b as u64 + carry as u64;
            let result = wide as u32;
            (result as u64, wide >> 32 != 0, ((a ^ result) & (b ^ result)) >> 31 != 0)
        };
        if set_flags {
            let n = if sf { result >> 63 != 0 } else { result >> 31 != 0 };
            self.nzcv = (n as u32) << 3 | ((result == 0) as u32) << 2 | (c as u32) << 1 | v as u32;
        }
        result
    }

    fn logic_flags(&mut self, result: u64, sf: bool) {
        let n = if sf { result >> 63 != 0 } else { result >> 31 & 1 != 0 };
        let zero = if sf { result == 0 } else { result as u32 == 0 };
        self.nzcv = (n as u32) << 3 | (zero as u32) << 2;
    }

    /// Runs until `pc` equals `until`.
    pub fn run(&mut self, until: u64, mut hook: impl FnMut(&mut Cpu) -> Result<bool, Trap>) -> Result<(), Trap> {
        while self.pc != until {
            if hook(self)? {
                continue;
            }
            self.step()?;
        }
        Ok(())
    }

    pub fn step(&mut self) -> Result<(), Trap> {
        let insn: u32 = unsafe { rd(self.pc) };
        let pc = self.pc;
        self.pc = pc.wrapping_add(4);
        let handled = match bits(insn, 28, 25) {
            0b1000 | 0b1001 => self.dp_imm(insn, pc),
            0b1010 | 0b1011 => self.branch_sys(insn, pc),
            0b0100 | 0b0110 | 0b1100 | 0b1110 => self.load_store(insn, pc),
            0b0101 | 0b1101 => self.dp_reg(insn),
            0b0111 | 0b1111 => self.simd_fp(insn),
            _ => false,
        };
        if handled {
            Ok(())
        } else {
            self.pc = pc;
            Err(if bits(insn, 31, 24) == 0xD4 { Trap::Exception(pc, insn) } else { Trap::Unsupported(pc, insn) })
        }
    }

    fn dp_imm(&mut self, insn: u32, pc: u64) -> bool {
        let sf = insn >> 31 != 0;
        let (rd_, rn) = (bits(insn, 4, 0), bits(insn, 9, 5));
        let size = if sf { 64 } else { 32 };
        match bits(insn, 25, 23) {
            0b000 | 0b001 => {
                let imm = sext(((bits(insn, 23, 5) << 2) | bits(insn, 30, 29)) as u64, 21);
                let value = if sf { (pc & !0xFFF).wrapping_add((imm << 12) as u64) } else { pc.wrapping_add(imm as u64) };
                self.set(rd_, value, true);
            }
            0b010 => {
                let mut imm = bits(insn, 21, 10) as u64;
                if bits(insn, 22, 22) == 1 {
                    imm <<= 12;
                }
                let (sub, flags) = (bits(insn, 30, 30) == 1, bits(insn, 29, 29) == 1);
                let a = self.xsp(rn);
                let result = if sub { self.add_carry(a, !imm, true, sf, flags) } else { self.add_carry(a, imm, false, sf, flags) };
                if flags { self.set(rd_, result, sf) } else { self.set_sp(rd_, result, sf) }
            }
            0b100 => {
                if !sf && bits(insn, 22, 22) == 1 {
                    return false;
                }
                let Some((imm, _)) = bit_masks(bits(insn, 22, 22), bits(insn, 15, 10), bits(insn, 21, 16), true) else { return false };
                let imm = imm & ones(size);
                let a = self.xr(rn);
                match bits(insn, 30, 29) {
                    0 => self.set_sp(rd_, a & imm, sf),
                    1 => self.set_sp(rd_, a | imm, sf),
                    2 => self.set_sp(rd_, a ^ imm, sf),
                    _ => {
                        self.logic_flags(a & imm, sf);
                        self.set(rd_, a & imm, sf);
                    }
                }
            }
            0b101 => {
                let hw = bits(insn, 22, 21);
                if !sf && hw > 1 {
                    return false;
                }
                let imm = (bits(insn, 20, 5) as u64) << (hw * 16);
                match bits(insn, 30, 29) {
                    0 => self.set(rd_, !imm, sf),
                    2 => self.set(rd_, imm, sf),
                    3 => {
                        let old = self.xr(rd_) & !(0xFFFFu64 << (hw * 16));
                        self.set(rd_, old | imm, sf);
                    }
                    _ => return false,
                }
            }
            0b110 => {
                let (n, immr, imms, opc) = (bits(insn, 22, 22), bits(insn, 21, 16), bits(insn, 15, 10), bits(insn, 30, 29));
                if opc == 3 || n != sf as u32 || (!sf && (immr > 31 || imms > 31)) {
                    return false;
                }
                let Some((wmask, tmask)) = bit_masks(n, imms, immr, false) else { return false };
                let src = self.xr(rn) & ones(size);
                let dst = if opc == 1 { self.xr(rd_) & ones(size) } else { 0 };
                let bot = (dst & !wmask) | (ror(src, immr, size) & wmask);
                let top = if opc == 0 && (src >> imms) & 1 == 1 { u64::MAX } else if opc == 1 { dst } else { 0 };
                self.set(rd_, (top & !tmask) | (bot & tmask), sf);
            }
            0b111 => {
                let (n, imms, rm) = (bits(insn, 22, 22), bits(insn, 15, 10), bits(insn, 20, 16));
                if bits(insn, 30, 29) != 0 || bits(insn, 21, 21) != 0 || n != sf as u32 || (!sf && imms > 31) {
                    return false;
                }
                let (hi, lo) = (self.xr(rn) & ones(size), self.xr(rm) & ones(size));
                let result = if imms == 0 { lo } else { (lo >> imms) | (hi << (size - imms)) };
                self.set(rd_, result, sf);
            }
            _ => return false,
        }
        true
    }

    fn branch_sys(&mut self, insn: u32, pc: u64) -> bool {
        if bits(insn, 30, 26) == 0b00101 {
            if insn >> 31 != 0 {
                self.x[30] = pc + 4;
            }
            self.pc = pc.wrapping_add((sext(bits(insn, 25, 0) as u64, 26) << 2) as u64);
        } else if bits(insn, 30, 25) == 0b011010 {
            let value = self.xr(bits(insn, 4, 0));
            let zero = if insn >> 31 != 0 { value == 0 } else { value as u32 == 0 };
            if zero != (bits(insn, 24, 24) == 1) {
                self.pc = pc.wrapping_add((sext(bits(insn, 23, 5) as u64, 19) << 2) as u64);
            }
        } else if bits(insn, 30, 25) == 0b011011 {
            let bit = (bits(insn, 31, 31) << 5) | bits(insn, 23, 19);
            let set = (self.xr(bits(insn, 4, 0)) >> bit) & 1 == 1;
            if set == (bits(insn, 24, 24) == 1) {
                self.pc = pc.wrapping_add((sext(bits(insn, 18, 5) as u64, 14) << 2) as u64);
            }
        } else if bits(insn, 31, 24) == 0b0101_0100 && bits(insn, 4, 4) == 0 {
            if self.cond(bits(insn, 3, 0)) {
                self.pc = pc.wrapping_add((sext(bits(insn, 23, 5) as u64, 19) << 2) as u64);
            }
        } else if bits(insn, 31, 22) == 0b11_0101_0100 {
            let (read, op0, rt) = (bits(insn, 21, 21) == 1, bits(insn, 20, 19), bits(insn, 4, 0));
            // Hints, barriers, PSTATE writes and cache maintenance have no effect here.
            if op0 >= 2 {
                let key = (bits(insn, 18, 16), bits(insn, 15, 12), bits(insn, 11, 8), bits(insn, 7, 5));
                if read {
                    let value = match key {
                        (3, 13, 0, 2) => self.tpidr,
                        (3, 4, 2, 0) => (self.nzcv as u64) << 28,
                        (3, 4, 4, 0) => self.fpcr,
                        (3, 4, 4, 1) => self.fpsr,
                        (3, 0, 0, 7) => 0x10, // DCZID_EL0: DC ZVA prohibited
                        (3, 0, 0, 1) => 0x8444_C004, // CTR_EL0
                        _ => return false,
                    };
                    self.set(rt, value, true);
                } else {
                    let value = self.xr(rt);
                    match key {
                        (3, 13, 0, 2) => self.tpidr = value,
                        (3, 4, 2, 0) => self.nzcv = (value >> 28) as u32 & 0xF,
                        (3, 4, 4, 0) => self.fpcr = value,
                        (3, 4, 4, 1) => self.fpsr = value,
                        _ => return false,
                    }
                }
            }
        } else if bits(insn, 31, 25) == 0b110_1011 {
            let target = self.xr(bits(insn, 9, 5));
            match bits(insn, 24, 21) {
                0 => self.pc = target,
                1 => {
                    self.x[30] = pc + 4;
                    self.pc = target;
                }
                2 => self.pc = target,
                _ => return false,
            }
        } else {
            return false;
        }
        true
    }

    fn extend(value: u64, option: u32, shift: u32) -> u64 {
        let extended = match option {
            0 => value as u8 as u64,
            1 => value as u16 as u64,
            2 => value as u32 as u64,
            3 => value,
            4 => value as i8 as u64,
            5 => value as i16 as u64,
            6 => value as i32 as u64,
            _ => value,
        };
        extended << shift
    }

    fn shifted(value: u64, kind: u32, amount: u32, sf: bool) -> u64 {
        let size = if sf { 64 } else { 32 };
        let value = value & ones(size);
        if amount == 0 {
            return value;
        }
        match kind {
            0 => value << amount,
            1 => value >> amount,
            2 => {
                if sf { ((value as i64) >> amount) as u64 } else { ((value as u32 as i32) >> amount) as u32 as u64 }
            }
            _ => ror(value, amount, size),
        }
    }

    fn dp_reg(&mut self, insn: u32) -> bool {
        let sf = insn >> 31 != 0;
        let size = if sf { 64 } else { 32 };
        let (rd_, rn, rm) = (bits(insn, 4, 0), bits(insn, 9, 5), bits(insn, 20, 16));
        if bits(insn, 28, 28) == 0 {
            if bits(insn, 24, 24) == 0 {
                let imm6 = bits(insn, 15, 10);
                if !sf && imm6 > 31 {
                    return false;
                }
                let mut b = Self::shifted(self.xr(rm), bits(insn, 23, 22), imm6, sf);
                if bits(insn, 21, 21) == 1 {
                    b = !b;
                }
                let a = self.xr(rn);
                let result = match bits(insn, 30, 29) {
                    0 => a & b,
                    1 => a | b,
                    2 => a ^ b,
                    _ => {
                        self.logic_flags(a & b, sf);
                        a & b
                    }
                };
                self.set(rd_, result, sf);
            } else {
                let (sub, flags) = (bits(insn, 30, 30) == 1, bits(insn, 29, 29) == 1);
                let (a, b, to_sp) = if bits(insn, 21, 21) == 0 {
                    let imm6 = bits(insn, 15, 10);
                    if bits(insn, 23, 22) == 3 || (!sf && imm6 > 31) {
                        return false;
                    }
                    (self.xr(rn), Self::shifted(self.xr(rm), bits(insn, 23, 22), imm6, sf), false)
                } else {
                    let imm3 = bits(insn, 12, 10);
                    if bits(insn, 23, 22) != 0 || imm3 > 4 {
                        return false;
                    }
                    (self.xsp(rn), Self::extend(self.xr(rm), bits(insn, 15, 13), imm3), !flags)
                };
                let result = if sub { self.add_carry(a, !b, true, sf, flags) } else { self.add_carry(a, b, false, sf, flags) };
                if to_sp { self.set_sp(rd_, result, sf) } else { self.set(rd_, result, sf) }
            }
            return true;
        }
        let (a, b) = (self.xr(rn), self.xr(rm));
        match bits(insn, 24, 21) {
            0b0000 => {
                if bits(insn, 15, 10) != 0 {
                    return false;
                }
                let (sub, flags) = (bits(insn, 30, 30) == 1, bits(insn, 29, 29) == 1);
                let carry = self.nzcv & 2 != 0;
                let result = self.add_carry(a, if sub { !b } else { b }, carry, sf, flags);
                self.set(rd_, result, sf);
            }
            0b0010 => {
                if bits(insn, 29, 29) != 1 || bits(insn, 10, 10) != 0 || bits(insn, 4, 4) != 0 {
                    return false;
                }
                if self.cond(bits(insn, 15, 12)) {
                    let b = if bits(insn, 11, 11) == 1 { rm as u64 } else { b };
                    if bits(insn, 30, 30) == 1 {
                        self.add_carry(a, !b, true, sf, true);
                    } else {
                        self.add_carry(a, b, false, sf, true);
                    }
                } else {
                    self.nzcv = bits(insn, 3, 0);
                }
            }
            0b0100 => {
                if bits(insn, 29, 29) != 0 || bits(insn, 11, 11) != 0 {
                    return false;
                }
                let result = if self.cond(bits(insn, 15, 12)) {
                    a
                } else {
                    match (bits(insn, 30, 30), bits(insn, 10, 10)) {
                        (0, 0) => b,
                        (0, _) => b.wrapping_add(1),
                        (_, 0) => !b,
                        _ => (!b).wrapping_add(1),
                    }
                };
                self.set(rd_, result, sf);
            }
            0b0110 => {
                if bits(insn, 29, 29) != 0 {
                    return false;
                }
                let (a, b) = (a & ones(size), b & ones(size));
                let opcode = bits(insn, 15, 10);
                let result = if bits(insn, 30, 30) == 0 {
                    match opcode {
                        2 => if b == 0 { 0 } else { a / b },
                        3 => {
                            if b == 0 {
                                0
                            } else if sf {
                                (a as i64).wrapping_div(b as i64) as u64
                            } else {
                                (a as u32 as i32).wrapping_div(b as u32 as i32) as u32 as u64
                            }
                        }
                        8..=11 => Self::shifted(a, opcode - 8, (b % size as u64) as u32, sf),
                        _ => return false,
                    }
                } else {
                    if rm != 0 {
                        return false;
                    }
                    match opcode {
                        0 => a.reverse_bits() >> (64 - size),
                        1 => {
                            let swapped = ((a & 0xFF00_FF00_FF00_FF00) >> 8) | ((a & 0x00FF_00FF_00FF_00FF) << 8);
                            swapped & ones(size)
                        }
                        2 if sf => ((a as u32).swap_bytes() as u64) | (((a >> 32) as u32).swap_bytes() as u64) << 32,
                        2 => (a as u32).swap_bytes() as u64,
                        3 if sf => a.swap_bytes(),
                        4 => if sf { a.leading_zeros() as u64 } else { (a as u32).leading_zeros() as u64 },
                        5 => {
                            let signed = if sf { a as i64 } else { a as u32 as i32 as i64 };
                            ((signed ^ (signed >> 63)).leading_zeros() - 1 - (64 - size)) as u64
                        }
                        _ => return false,
                    }
                };
                self.set(rd_, result, sf);
            }
            0b1000..=0b1111 => {
                if bits(insn, 30, 29) != 0 {
                    return false;
                }
                let ra = self.xr(bits(insn, 14, 10));
                let sub = bits(insn, 15, 15) == 1;
                let product = match bits(insn, 23, 21) {
                    0 => a.wrapping_mul(b),
                    1 if sf => ((a as i32 as i64).wrapping_mul(b as i32 as i64)) as u64,
                    5 if sf => (a as u32 as u64).wrapping_mul(b as u32 as u64),
                    2 if sf && !sub => {
                        self.set(rd_, ((a as i64 as i128 * b as i64 as i128) >> 64) as u64, true);
                        return true;
                    }
                    6 if sf && !sub => {
                        self.set(rd_, ((a as u128 * b as u128) >> 64) as u64, true);
                        return true;
                    }
                    _ => return false,
                };
                self.set(rd_, if sub { ra.wrapping_sub(product) } else { ra.wrapping_add(product) }, sf);
            }
            _ => return false,
        }
        true
    }

    unsafe fn load_int(addr: u64, size: u32) -> u64 {
        unsafe {
            match size {
                0 => rd::<u8>(addr) as u64,
                1 => rd::<u16>(addr) as u64,
                2 => rd::<u32>(addr) as u64,
                _ => rd::<u64>(addr),
            }
        }
    }
    unsafe fn store_int(addr: u64, size: u32, value: u64) {
        unsafe {
            match size {
                0 => wr(addr, value as u8),
                1 => wr(addr, value as u16),
                2 => wr(addr, value as u32),
                _ => wr(addr, value),
            }
        }
    }
    /// Loads `1 << size` bytes into a SIMD register, zeroing the rest.
    pub(crate) unsafe fn load_vec(&mut self, reg: u32, addr: u64, size: u32) {
        let mut bytes = [0u8; 16];
        unsafe { std::ptr::copy_nonoverlapping(addr as *const u8, bytes.as_mut_ptr(), 1 << size) };
        self.v[reg as usize] = u128::from_le_bytes(bytes);
    }
    pub(crate) unsafe fn store_vec(&self, reg: u32, addr: u64, size: u32) {
        let bytes = self.v[reg as usize].to_le_bytes();
        unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), addr as *mut u8, 1 << size) };
    }

    fn load_store(&mut self, insn: u32, pc: u64) -> bool {
        let vector = bits(insn, 26, 26) == 1;
        let (rt, rn) = (bits(insn, 4, 0), bits(insn, 9, 5));
        match bits(insn, 29, 28) {
            0b00 if vector => self.simd_struct(insn),
            0b00 => {
                if bits(insn, 24, 24) != 0 {
                    return false;
                }
                let (size, o2, load, o1) = (bits(insn, 31, 30), bits(insn, 23, 23), bits(insn, 22, 22) == 1, bits(insn, 21, 21));
                let (rs, rt2) = (bits(insn, 20, 16), bits(insn, 14, 10));
                let addr = self.xsp(rn);
                // Single-threaded: exclusives always succeed and ordered accesses are plain accesses.
                unsafe {
                    match (o2, o1) {
                        (0, 0) | (1, 0) => {
                            if load {
                                let value = Self::load_int(addr, size);
                                self.set(rt, value, true);
                            } else {
                                Self::store_int(addr, size, self.xr(rt));
                                if o2 == 0 {
                                    self.set(rs, 0, true);
                                }
                            }
                        }
                        (0, 1) if size >= 2 => {
                            let step = 1u64 << size;
                            if load {
                                let (first, second) = (Self::load_int(addr, size), Self::load_int(addr + step, size));
                                self.set(rt, first, true);
                                self.set(rt2, second, true);
                            } else {
                                Self::store_int(addr, size, self.xr(rt));
                                Self::store_int(addr + step, size, self.xr(rt2));
                                self.set(rs, 0, true);
                            }
                        }
                        _ => return false,
                    }
                }
                true
            }
            0b01 => {
                let addr = pc.wrapping_add((sext(bits(insn, 23, 5) as u64, 19) << 2) as u64);
                let opc = bits(insn, 31, 30);
                unsafe {
                    if vector {
                        if opc == 3 {
                            return false;
                        }
                        self.load_vec(rt, addr, opc + 2);
                    } else {
                        match opc {
                            0 => self.set(rt, rd::<u32>(addr) as u64, true),
                            1 => self.set(rt, rd::<u64>(addr), true),
                            2 => self.set(rt, rd::<i32>(addr) as i64 as u64, true),
                            _ => {}
                        }
                    }
                }
                true
            }
            0b10 => {
                let (opc, mode, load) = (bits(insn, 31, 30), bits(insn, 24, 23), bits(insn, 22, 22) == 1);
                let rt2 = bits(insn, 14, 10);
                let scale = if vector { 2 + opc } else { 2 + (opc >> 1) };
                if (vector && opc == 3) || (!vector && (opc == 3 || (opc == 1 && !load))) {
                    return false;
                }
                let offset = (sext(bits(insn, 21, 15) as u64, 7) << scale) as u64;
                let base = self.xsp(rn);
                let addr = if mode == 1 { base } else { base.wrapping_add(offset) };
                let step = 1u64 << scale;
                unsafe {
                    if vector {
                        if load {
                            self.load_vec(rt, addr, scale);
                            self.load_vec(rt2, addr + step, scale);
                        } else {
                            self.store_vec(rt, addr, scale);
                            self.store_vec(rt2, addr + step, scale);
                        }
                    } else if load {
                        let (mut first, mut second) = (Self::load_int(addr, scale), Self::load_int(addr + step, scale));
                        if opc == 1 {
                            first = first as i32 as i64 as u64;
                            second = second as i32 as i64 as u64;
                        }
                        self.set(rt, first, true);
                        self.set(rt2, second, true);
                    } else {
                        Self::store_int(addr, scale, self.xr(rt));
                        Self::store_int(addr + step, scale, self.xr(rt2));
                    }
                }
                if mode == 1 || mode == 3 {
                    self.set_sp(rn, base.wrapping_add(offset), true);
                }
                true
            }
            _ => {
                let (size, opc) = (bits(insn, 31, 30), bits(insn, 23, 22));
                let base = self.xsp(rn);
                let mut writeback = None;
                let addr = if bits(insn, 24, 24) == 1 {
                    let scale = if vector && opc >= 2 { 4 } else { size };
                    base.wrapping_add((bits(insn, 21, 10) as u64) << scale)
                } else if bits(insn, 21, 21) == 0 {
                    let offset = sext(bits(insn, 20, 12) as u64, 9) as u64;
                    match bits(insn, 11, 10) {
                        1 => {
                            writeback = Some(base.wrapping_add(offset));
                            base
                        }
                        3 => {
                            writeback = Some(base.wrapping_add(offset));
                            base.wrapping_add(offset)
                        }
                        _ => base.wrapping_add(offset),
                    }
                } else {
                    if bits(insn, 11, 10) != 2 {
                        return false;
                    }
                    let option = bits(insn, 15, 13);
                    if option & 2 == 0 {
                        return false;
                    }
                    let scale = if vector && opc >= 2 { 4 } else { size };
                    let shift = if bits(insn, 12, 12) == 1 { scale } else { 0 };
                    base.wrapping_add(Self::extend(self.xr(bits(insn, 20, 16)), option, shift))
                };
                unsafe {
                    if vector {
                        let width = match (size, opc) {
                            (_, 0 | 1) => size,
                            (0, _) => 4,
                            _ => return false,
                        };
                        if opc & 1 == 1 { self.load_vec(rt, addr, width) } else { self.store_vec(rt, addr, width) }
                    } else {
                        match opc {
                            0 => Self::store_int(addr, size, self.xr(rt)),
                            1 => {
                                let value = Self::load_int(addr, size);
                                self.set(rt, value, true);
                            }
                            _ if size == 3 => {
                                if opc != 2 {
                                    return false;
                                }
                            }
                            _ => {
                                if size == 2 && opc == 3 {
                                    return false;
                                }
                                let value = sext(Self::load_int(addr, size), 8 << size) as u64;
                                self.set(rt, value, opc == 2);
                            }
                        }
                    }
                }
                if let Some(value) = writeback {
                    self.set_sp(rn, value, true);
                }
                true
            }
        }
    }
}
