//! Runs Android libraries in the interpreter, standing in for the C library functions they import.

use crate::a64::{Cpu, Trap, wr};
use crate::elf::Library;
use std::ffi::{CStr, CString};
use std::path::PathBuf;

/// Calls to imports land on these addresses, which no real mapping can occupy.
const HOOK_BASE: u64 = 0xF00D_0000_0000_0000;
const RETURN: u64 = HOOK_BASE - 4;
const STACK_SIZE: usize = 4 << 20;
// shortcut: a fixed step budget stands in for a timeout; raise it if a slow phone trips it on valid input.
const STEP_BUDGET: u64 = 40_000_000_000;

pub struct Machine {
    cpu: Cpu,
    libraries: Vec<Library>,
    imports: Vec<String>,
    library_dir: PathBuf,
    stack: Vec<u8>,
    // Kept alive because `cpu.tpidr` points into it.
    _tls: Vec<u64>,
    errno: Box<i32>,
    strings: Vec<CString>,
}

fn c_str<'a>(addr: u64) -> &'a CStr {
    unsafe { CStr::from_ptr(addr as *const libc::c_char) }
}

/// Fills a bionic AArch64 `struct stat` from the host's.
unsafe fn write_stat(addr: u64, host: &libc::stat) {
    unsafe {
        std::ptr::write_bytes(addr as *mut u8, 0, 128);
        wr(addr, host.st_dev as u64);
        wr(addr + 8, host.st_ino as u64);
        // S_IF* and permission bits have the same values on Linux and Darwin.
        wr(addr + 16, host.st_mode as u32);
        wr(addr + 20, host.st_nlink as u32);
        wr(addr + 24, host.st_uid as u32);
        wr(addr + 28, host.st_gid as u32);
        wr(addr + 32, host.st_rdev as u64);
        wr(addr + 48, host.st_size as i64);
        wr(addr + 56, host.st_blksize as i32);
        wr(addr + 64, host.st_blocks as i64);
        wr(addr + 72, host.st_atime as i64);
        wr(addr + 88, host.st_mtime as i64);
        wr(addr + 104, host.st_ctime as i64);
    }
}

impl Machine {
    pub fn new(library_dir: PathBuf) -> Machine {
        let mut tls = vec![0u64; 64];
        // Bionic keeps the stack-protector canary in TLS slot 5.
        tls[5] = 0x5AC0_BA5E_D00D_F00D;
        let mut cpu = Cpu::new();
        cpu.tpidr = tls.as_ptr() as u64;
        Machine { cpu, libraries: Vec::new(), imports: Vec::new(), library_dir, stack: vec![0; STACK_SIZE], _tls: tls, errno: Box::new(0), strings: Vec::new() }
    }

    /// Loads a library from the library directory and returns its handle (index + 1).
    pub fn load(&mut self, name: &str) -> Result<u64, String> {
        let file_name = name.rsplit('/').next().unwrap_or(name);
        let file = std::fs::read(self.library_dir.join(file_name)).map_err(|error| format!("cannot read {file_name}: {error}"))?;
        let imports = &mut self.imports;
        let library = Library::load(&file, |symbol| {
            let index = imports.iter().position(|known| known == symbol).unwrap_or_else(|| {
                imports.push(symbol.to_string());
                imports.len() - 1
            });
            HOOK_BASE + index as u64 * 4
        })?;
        self.libraries.push(library);
        Ok(self.libraries.len() as u64)
    }

    pub fn symbol(&self, handle: u64, name: &str) -> Option<u64> {
        self.libraries.get(handle.checked_sub(1)? as usize)?.symbol(name)
    }

    /// Calls a guest function with integer arguments and returns x0.
    pub fn call(&mut self, function: u64, args: &[u64]) -> Result<u64, String> {
        self.cpu.x[..args.len()].copy_from_slice(args);
        self.cpu.x[30] = RETURN;
        self.cpu.sp = (self.stack.as_ptr() as u64 + STACK_SIZE as u64 - 64) & !15;
        self.cpu.pc = function;
        let mut steps = 0u64;
        while self.cpu.pc != RETURN {
            if self.cpu.pc >= HOOK_BASE {
                let index = ((self.cpu.pc - HOOK_BASE) / 4) as usize;
                let name = self.imports.get(index).cloned().ok_or("call to an unknown import")?;
                let result = self.import(&name)?;
                self.cpu.x[0] = result;
                self.cpu.pc = self.cpu.x[30];
                continue;
            }
            self.cpu.step().map_err(|trap| match trap {
                Trap::Unsupported(_, insn) => format!("unsupported instruction {insn:#010x}"),
                Trap::Exception(_, insn) => format!("the library trapped ({insn:#010x})"),
            })?;
            steps += 1;
            if steps > STEP_BUDGET {
                return Err("the library ran for too long".into());
            }
        }
        Ok(self.cpu.x[0])
    }

    fn fail(&mut self, result: i64) -> u64 {
        if result < 0 {
            // Low errno values (ENOENT, EEXIST, EACCES...) agree between Darwin and Linux.
            *self.errno = std::io::Error::last_os_error().raw_os_error().unwrap_or(5);
        }
        result as u64
    }

    fn import(&mut self, name: &str) -> Result<u64, String> {
        let x = self.cpu.x;
        Ok(unsafe {
            match name {
                "malloc" => libc::malloc(x[0] as usize) as u64,
                "calloc" => libc::calloc(x[0] as usize, x[1] as usize) as u64,
                "realloc" => libc::realloc(x[0] as *mut _, x[1] as usize) as u64,
                "free" => {
                    libc::free(x[0] as *mut _);
                    0
                }
                "memcpy" | "__memcpy_chk" | "memmove" | "__memmove_chk" => {
                    libc::memmove(x[0] as *mut _, x[1] as *const _, x[2] as usize);
                    x[0]
                }
                "memset" | "__memset_chk" => {
                    libc::memset(x[0] as *mut _, x[1] as i32, x[2] as usize);
                    x[0]
                }
                "memcmp" => libc::memcmp(x[0] as *const _, x[1] as *const _, x[2] as usize) as i64 as u64,
                "strlen" => libc::strlen(x[0] as *const _) as u64,
                "strcmp" => libc::strcmp(x[0] as *const _, x[1] as *const _) as i64 as u64,
                "strcpy" => libc::strcpy(x[0] as *mut _, x[1] as *const _) as u64,
                "strncpy" => libc::strncpy(x[0] as *mut _, x[1] as *const _, x[2] as usize) as u64,
                "open" => {
                    let linux = x[1] as i32;
                    let mut flags = linux & 3;
                    for (from, to) in [(0x40, libc::O_CREAT), (0x80, libc::O_EXCL), (0x200, libc::O_TRUNC), (0x400, libc::O_APPEND)] {
                        if linux & from != 0 {
                            flags |= to;
                        }
                    }
                    let result = libc::open(x[0] as *const _, flags, x[2] as libc::c_uint);
                    self.fail(result as i64)
                }
                "close" => self.fail(libc::close(x[0] as i32) as i64),
                "read" => self.fail(libc::read(x[0] as i32, x[1] as *mut _, x[2] as usize) as i64),
                "write" => self.fail(libc::write(x[0] as i32, x[1] as *const _, x[2] as usize) as i64),
                "ftruncate" => self.fail(libc::ftruncate(x[0] as i32, x[1] as i64) as i64),
                "mkdir" => self.fail(libc::mkdir(x[0] as *const _, x[1] as libc::mode_t) as i64),
                "chmod" => self.fail(libc::chmod(x[0] as *const _, x[1] as libc::mode_t) as i64),
                "umask" => libc::umask(x[0] as libc::mode_t) as u64,
                "fstat" | "lstat" | "stat" => {
                    let mut host: libc::stat = std::mem::zeroed();
                    let result = match name {
                        "fstat" => libc::fstat(x[0] as i32, &mut host),
                        "lstat" => libc::lstat(x[0] as *const _, &mut host),
                        _ => libc::stat(x[0] as *const _, &mut host),
                    };
                    if result == 0 {
                        write_stat(x[1], &host);
                    }
                    self.fail(result as i64)
                }
                "gettimeofday" => {
                    let mut now: libc::timeval = std::mem::zeroed();
                    libc::gettimeofday(&mut now, std::ptr::null_mut());
                    if x[0] != 0 {
                        wr(x[0], now.tv_sec as i64);
                        wr(x[0] + 8, now.tv_usec as i64);
                    }
                    0
                }
                "__errno" => &mut *self.errno as *mut i32 as u64,
                "__system_property_get" => {
                    let value = b"no s/n number\0";
                    std::ptr::copy_nonoverlapping(value.as_ptr(), x[1] as *mut u8, value.len());
                    value.len() as u64 - 1
                }
                "arc4random" => libc::arc4random() as u64,
                "dlopen" => self.load(c_str(x[0]).to_str().unwrap_or("")).unwrap_or(0),
                "dlsym" => self.symbol(x[0], c_str(x[1]).to_str().unwrap_or("")).unwrap_or(0),
                "dlclose" => 0,
                // Single-threaded, so locks always succeed. pthread_once is skipped as other loaders of this library do.
                name if name.starts_with("pthread_") => 0,
                "__stack_chk_fail" => return Err("the library detected stack corruption".into()),
                other => return Err(format!("the library called {other}, which is not provided")),
            }
        })
    }

    /// Calls a guest function whose first argument is a C string.
    pub fn call_with_str(&mut self, function: u64, text: &str, rest: &[u64]) -> Result<u64, String> {
        let text = CString::new(text).map_err(|_| "string contains a NUL byte")?;
        let mut args = vec![text.as_ptr() as u64];
        args.extend_from_slice(rest);
        // The guest may keep the pointer (a path, an identifier), so the string lives as long as the machine.
        self.strings.push(text);
        self.call(function, &args)
    }

    /// Reads `len` bytes the guest handed back.
    pub fn bytes(addr: u64, len: u32) -> Vec<u8> {
        if addr == 0 {
            return Vec::new();
        }
        unsafe { std::slice::from_raw_parts(addr as *const u8, len as usize).to_vec() }
    }
}
