//! Differential test: runs random register-only instructions on the host CPU and in the interpreter.
#![cfg(all(target_arch = "aarch64", target_os = "macos"))]

use sakura_signer::a64::{Cpu, Trap};

core::arch::global_asm!(include_str!("thunk.s"));

#[repr(C, align(16))]
#[derive(Clone)]
struct State {
    x: [u64; 31],
    sp: u64,
    nzcv: u64,
    pad: u64,
    v: [u128; 32],
}

unsafe extern "C" {
    fn diff_thunk(state: *mut State, code: *const u8);
    fn pthread_jit_write_protect_np(enabled: i32);
    fn sys_icache_invalidate(start: *mut u8, len: usize);
}

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
    /// Values biased toward edge cases.
    fn value(&mut self) -> u64 {
        match self.next() % 8 {
            0 => 0,
            1 => u64::MAX,
            2 => 1 << (self.next() % 64),
            3 => self.next() & 0xFF,
            4 => 0x8000_0000_0000_0000,
            5 => 0x7FFF_FFFF,
            _ => self.next(),
        }
    }
}

static mut CURRENT: u32 = 0;
extern "C" fn on_sigill(_: i32) {
    let insn = unsafe { CURRENT };
    eprintln!("host rejected an instruction the interpreter accepts: {insn:#010x}");
    std::process::exit(3);
}

fn run_class(name: &str, seed: u64, count: usize, make: impl Fn(&mut Rng) -> u32) {
    run(name, seed, count, false, false, make)
}

/// With `memory`, x0 points into a buffer and x1 holds a small offset, so loads and stores can be compared;
/// the buffer is reset before each side runs and compared afterwards.
fn run(name: &str, seed: u64, count: usize, must_support: bool, memory: bool, make: impl Fn(&mut Rng) -> u32) {
    unsafe {
        libc::signal(libc::SIGILL, on_sigill as *const () as usize);
        let page = libc::mmap(std::ptr::null_mut(), 16384, libc::PROT_READ | libc::PROT_WRITE | libc::PROT_EXEC, libc::MAP_PRIVATE | libc::MAP_ANON | libc::MAP_JIT, -1, 0) as *mut u8;
        assert!(page as isize != -1);
        let mut rng = Rng(seed);
        let (mut ran, mut skipped) = (0, 0);
        let mut buffer = vec![0u8; 512];
        for _ in 0..count {
            let insn = make(&mut rng);
            let mut state = State { x: [0; 31], sp: 0, nzcv: (rng.next() & 0xF) << 28, pad: 0, v: [0; 32] };
            for r in 0..29 {
                state.x[r] = rng.value();
            }
            for r in 0..32 {
                state.v[r] = (rng.value() as u128) << 64 | rng.value() as u128;
            }
            let original: Vec<u8> = (0..buffer.len()).map(|_| rng.next() as u8).collect();
            if memory {
                state.x[0] = buffer.as_mut_ptr().add(128) as u64;
                state.x[1] = rng.next() % 64;
            }
            buffer.copy_from_slice(&original);
            // First pass with a NOP captures the registers the thunk cannot choose (x18, x29, x30, sp).
            pthread_jit_write_protect_np(0);
            (page as *mut u32).write(0xD503201F);
            (page.add(4) as *mut u32).write(0xD65F03C0);
            pthread_jit_write_protect_np(1);
            sys_icache_invalidate(page, 8);
            let mut before = state.clone();
            diff_thunk(&mut before, page);
            let mut cpu = Cpu::new();
            cpu.x.copy_from_slice(&state.x);
            cpu.x[18] = before.x[18];
            cpu.x[29] = before.x[29];
            cpu.x[30] = before.x[30];
            cpu.sp = before.sp;
            cpu.nzcv = (state.nzcv >> 28) as u32;
            cpu.v = state.v;
            cpu.pc = page as u64;
            let initial = (cpu.x[18], cpu.x[29], cpu.x[30], cpu.sp);
            (page as *mut u32).cast::<u32>().read();
            // The interpreter reads the instruction from memory, so write it first.
            pthread_jit_write_protect_np(0);
            (page as *mut u32).write(insn);
            pthread_jit_write_protect_np(1);
            sys_icache_invalidate(page, 8);
            match cpu.step() {
                Err(Trap::Unsupported(..)) | Err(Trap::Exception(..)) => {
                    assert!(!must_support, "{name}: interpreter rejects {insn:#010x}");
                    skipped += 1;
                    continue;
                }
                Ok(()) => {}
            }
            if (cpu.x[18], cpu.x[29], cpu.x[30], cpu.sp) != initial || cpu.pc != page as u64 + 4 {
                skipped += 1;
                continue;
            }
            CURRENT = insn;
            // Swap contents, not the Vec: x0 points into this allocation.
            let interpreted = buffer.clone();
            buffer.copy_from_slice(&original);
            let mut native = state.clone();
            diff_thunk(&mut native, page);
            ran += 1;
            for r in 0..29 {
                if r != 18 {
                    assert_eq!(cpu.x[r], native.x[r], "{name}: x{r} differs for {insn:#010x}, inputs {:x?}", &state.x[..]);
                }
            }
            assert_eq!(cpu.nzcv as u64, native.nzcv >> 28, "{name}: flags differ for {insn:#010x}, inputs {:x?} nzcv {:x}", &state.x[..], state.nzcv >> 28);
            assert!(interpreted == buffer, "{name}: memory differs for {insn:#010x}");
            for r in 0..32 {
                // NaN payload and sign propagation is not modelled; nothing the signer runs depends on it.
                if f64::from_bits(native.v[r] as u64).is_nan() || f32::from_bits(native.v[r] as u32).is_nan() {
                    continue;
                }
                assert_eq!(cpu.v[r], native.v[r], "{name}: v{r} differs for {insn:#010x}: before {:#034x} x {:x?}", state.v[r], &state.x[..4]);
            }
        }
        eprintln!("{name}: compared {ran}, skipped {skipped}");
        assert!(must_support || ran > count / 50, "{name}: too few instructions were comparable");
    }
}

#[test]
fn data_processing_immediate() {
    run_class("dp-imm", 0x1234_5678_9ABC_DEF1, 400_000, |rng| (rng.next() as u32 & !(0xF << 25)) | 0b1000 << 25 | ((rng.next() as u32 & 1) << 25));
}

#[test]
fn data_processing_register() {
    run_class("dp-reg", 0x0BAD_C0DE_1234_5679, 600_000, |rng| (rng.next() as u32 & !(0xF << 25)) | 0b0101 << 25 | ((rng.next() as u32 & 1) << 28));
}

#[test]
fn simd_and_fp() {
    run_class("simd-fp", 0x5EED_5EED_5EED_5EE1, 1_500_000, |rng| (rng.next() as u32 & !(0xF << 25)) | 0b0111 << 25 | ((rng.next() as u32 & 1) << 28));
}

/// Instructions compilers commonly emit, assembled by clang: `encoding ; assembly` per line.
#[test]
fn known_instructions() {
    for line in include_str!("known.txt").lines() {
        let (word, text) = line.split_once(" ; ").unwrap();
        let insn = u32::from_str_radix(word, 16).unwrap();
        run(text, insn as u64 | 1 << 40, 300, true, false, |_| insn);
    }
}

/// LD1..LD4 / ST1..ST4 single lane and LD1R..LD4R, with and without post-index (#147).
#[test]
fn simd_single_structure() {
    // The instruction from #147, ld1 {v11.s}[1], with its base moved to x0.
    run("ld1 {v11.s}[1], [x0]", 147, 300, true, true, |_| 0x0d4091cb & !(0x1F << 5));
    run("simd-single", 0x5EED_0147_0000_0001, 200_000, false, true, |rng| {
        let post = rng.next() as u32 & 1;
        let rm = if post == 0 { 0 } else if rng.next() & 1 == 0 { 31 } else { 1 };
        0x0D00_0000 | (rng.next() as u32 & 1) << 30 | post << 23 | (rng.next() as u32 & 0b11) << 21 | rm << 16
            | (rng.next() as u32 & 0xFC00) | (rng.next() as u32 & 0x1F)
    });
}
