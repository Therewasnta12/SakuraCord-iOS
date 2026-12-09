//! Loads an AArch64 Android shared library into ordinary memory for the interpreter.

use crate::a64::{rd, wr};
use std::ffi::CStr;

pub struct Library {
    base: *mut u8,
    size: usize,
    symtab: u64,
    strtab: u64,
    symbols: u64,
}

// The mapping is only touched by the interpreter that owns the library.
unsafe impl Send for Library {}

impl Drop for Library {
    fn drop(&mut self) {
        unsafe { libc::munmap(self.base.cast(), self.size) };
    }
}

fn field<T: Copy>(file: &[u8], offset: u64) -> Result<T, String> {
    let end = offset as usize + size_of::<T>();
    if end > file.len() {
        return Err("library file is truncated".into());
    }
    Ok(unsafe { file.as_ptr().add(offset as usize).cast::<T>().read_unaligned() })
}

impl Library {
    /// `import` maps an undefined symbol name to the address calls to it should reach.
    pub fn load(file: &[u8], mut import: impl FnMut(&str) -> u64) -> Result<Library, String> {
        if file.len() < 64 || &file[..4] != b"\x7fELF" || file[4] != 2 || field::<u16>(file, 18)? != 183 {
            return Err("not an AArch64 ELF library".into());
        }
        let (phoff, phentsize, phnum) = (field::<u64>(file, 32)?, field::<u16>(file, 54)? as u64, field::<u16>(file, 56)? as u64);
        let mut span = 0u64;
        for i in 0..phnum {
            let ph = phoff + i * phentsize;
            if field::<u32>(file, ph)? == 1 {
                span = span.max(field::<u64>(file, ph + 16)? + field::<u64>(file, ph + 40)?);
            }
        }
        let size = ((span + 0xFFFF) & !0xFFFF) as usize;
        if size == 0 || size > 1 << 30 {
            return Err("library has no loadable segments".into());
        }
        let base = unsafe { libc::mmap(std::ptr::null_mut(), size, libc::PROT_READ | libc::PROT_WRITE, libc::MAP_PRIVATE | libc::MAP_ANON, -1, 0) };
        if base == libc::MAP_FAILED {
            return Err("could not allocate memory for the library".into());
        }
        let mut library = Library { base: base.cast(), size, symtab: 0, strtab: 0, symbols: 0 };
        let b = base as u64;
        let mut dynamic = None;
        for i in 0..phnum {
            let ph = phoff + i * phentsize;
            let (kind, offset, vaddr, filesz) = (field::<u32>(file, ph)?, field::<u64>(file, ph + 8)?, field::<u64>(file, ph + 16)?, field::<u64>(file, ph + 32)?);
            if kind == 1 {
                let data = file.get(offset as usize..(offset + filesz) as usize).ok_or("library segment is outside the file")?;
                unsafe { std::ptr::copy_nonoverlapping(data.as_ptr(), library.base.add(vaddr as usize), data.len()) };
            } else if kind == 2 {
                dynamic = Some((vaddr, field::<u64>(file, ph + 40)?));
            }
        }
        let (dyn_addr, dyn_size) = dynamic.ok_or("library has no dynamic section")?;
        let (mut rela, mut pltrel, mut relr, mut hash) = ((0u64, 0u64), (0u64, 0u64), (0u64, 0u64), 0u64);
        for i in 0..dyn_size / 16 {
            let (tag, value): (u64, u64) = unsafe { (rd(b + dyn_addr + i * 16), rd(b + dyn_addr + i * 16 + 8)) };
            match tag {
                0 => break,
                4 => hash = value,
                5 => library.strtab = b + value,
                6 => library.symtab = b + value,
                7 => rela.0 = value,
                8 => rela.1 = value,
                23 => pltrel.0 = value,
                2 => pltrel.1 = value,
                36 | 0x6FFF_E000 => relr.0 = value,
                35 | 0x6FFF_E001 => relr.1 = value,
                0x6000_000F | 0x6000_0011 => return Err("library uses packed Android relocations, which are not supported".into()),
                _ => {}
            }
        }
        if library.symtab == 0 || library.strtab == 0 {
            return Err("library has no symbol table".into());
        }
        // The symbol count comes from the section headers, or the SysV hash table when they are stripped.
        let (shoff, shentsize, shnum) = (field::<u64>(file, 40)?, field::<u16>(file, 58)? as u64, field::<u16>(file, 60)? as u64);
        for i in 0..shnum {
            let sh = shoff + i * shentsize;
            if field::<u32>(file, sh + 4).unwrap_or(0) == 11 {
                library.symbols = field::<u64>(file, sh + 32)? / 24;
            }
        }
        if library.symbols == 0 && hash != 0 {
            library.symbols = unsafe { rd::<u32>(b + hash + 4) } as u64;
        }
        if library.symbols == 0 {
            return Err("cannot determine the library's symbol count".into());
        }

        // RELR: a compact list of addresses that each need the load base added.
        let mut at = 0u64;
        for i in 0..relr.1 / 8 {
            let entry: u64 = unsafe { rd(b + relr.0 + i * 8) };
            if entry & 1 == 0 {
                unsafe { wr(b + entry, rd::<u64>(b + entry).wrapping_add(b)) };
                at = entry + 8;
            } else {
                for bit in 0..63 {
                    if entry >> (bit + 1) & 1 == 1 {
                        let slot = b + at + bit * 8;
                        unsafe { wr(slot, rd::<u64>(slot).wrapping_add(b)) };
                    }
                }
                at += 63 * 8;
            }
        }
        for (table, bytes) in [rela, pltrel] {
            for i in 0..bytes / 24 {
                let entry = b + table + i * 24;
                let (offset, info, addend): (u64, u64, i64) = unsafe { (rd(entry), rd(entry + 8), rd(entry + 16)) };
                if offset + 8 > size as u64 {
                    return Err("relocation is outside the library".into());
                }
                let value = match info as u32 {
                    0 => continue,
                    1027 => b.wrapping_add(addend as u64),
                    257 | 1025 | 1026 => {
                        let symbol = library.symtab + (info >> 32) * 24;
                        let (name, shndx, value): (u32, u16, u64) = unsafe { (rd(symbol), rd(symbol + 6), rd(symbol + 8)) };
                        let target = if shndx != 0 { b + value } else { import(library.name(name)) };
                        target.wrapping_add(addend as u64)
                    }
                    other => return Err(format!("unsupported relocation type {other}")),
                };
                unsafe { wr(b + offset, value) };
            }
        }
        Ok(library)
    }

    fn name(&self, offset: u32) -> &str {
        unsafe { CStr::from_ptr((self.strtab + offset as u64) as *const libc::c_char) }.to_str().unwrap_or("")
    }

    /// Address of a symbol this library defines.
    pub fn symbol(&self, wanted: &str) -> Option<u64> {
        (0..self.symbols).find_map(|i| {
            let symbol = self.symtab + i * 24;
            let (name, shndx, value): (u32, u16, u64) = unsafe { (rd(symbol), rd(symbol + 6), rd(symbol + 8)) };
            (shndx != 0 && self.name(name) == wanted).then(|| self.base as u64 + value)
        })
    }
}
