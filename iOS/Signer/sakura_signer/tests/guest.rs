//! Runs a C program in the interpreter and natively, and compares the results.
//! Build the guests with `tests/guest/build.sh <dir>` and set SIGNER_GUEST_DIR=<dir>; skipped otherwise.
#![cfg(all(target_arch = "aarch64", target_os = "macos"))]

use sakura_signer::machine::Machine;
use std::ffi::CString;
use std::path::PathBuf;

#[test]
fn guest_program_matches_host() {
    let Ok(dir) = std::env::var("SIGNER_GUEST_DIR") else {
        eprintln!("SIGNER_GUEST_DIR not set; skipping");
        return;
    };
    let dir = PathBuf::from(dir);
    let scratch = dir.join("scratch");
    std::fs::create_dir_all(&scratch).unwrap();
    let scratch_c = CString::new(scratch.to_str().unwrap()).unwrap();
    let expected = unsafe {
        let host = CString::new(dir.join("libselftest_host.dylib").to_str().unwrap()).unwrap();
        let handle = libc::dlopen(host.as_ptr(), libc::RTLD_NOW);
        assert!(!handle.is_null(), "host build missing");
        let selftest: extern "C" fn(*const libc::c_char) -> u64 = std::mem::transmute(libc::dlsym(handle, c"selftest".as_ptr()));
        selftest(scratch_c.as_ptr())
    };
    for level in ["O0", "O2", "O3"] {
        let mut machine = Machine::new(dir.join(level));
        let library = machine.load("libselftest.so").unwrap();
        let selftest = machine.symbol(library, "selftest").unwrap();
        let started = std::time::Instant::now();
        let result = machine.call_with_str(selftest, scratch.to_str().unwrap(), &[]).unwrap();
        eprintln!("{level}: {result:#x} in {:?}", started.elapsed());
        assert_eq!(result, expected, "{level} digest differs from the host's");
    }
}
