//! Apple's anisette library (from Apple Music for Android), driven through the interpreter.

use crate::machine::Machine;
use std::path::{Path, PathBuf};

/// The account ID ADI uses for machine-level provisioning.
const DSID: u64 = -2i64 as u64;

pub struct Adi {
    machine: Machine,
    core: u64,
    state_dir: PathBuf,
}

fn check(code: u64) -> Result<(), String> {
    match code as i32 {
        0 => Ok(()),
        code => Err(format!("ADI error {code}")),
    }
}

impl Adi {
    /// `library_dir` holds libstoreservicescore.so and libCoreADI.so; `state_dir` receives provisioning data.
    pub fn new(library_dir: &Path, state_dir: &Path) -> Result<Adi, String> {
        let mut machine = Machine::new(library_dir.to_path_buf());
        let core = machine.load("libstoreservicescore.so")?;
        let mut adi = Adi { machine, core, state_dir: state_dir.to_path_buf() };
        let directory = library_dir.to_str().ok_or("library path is not UTF-8")?.to_string();
        let load = adi.function("kq56gsgHG6")?;
        check(adi.machine.call_with_str(load, &directory, &[])?)?;
        Ok(adi)
    }

    fn function(&self, name: &str) -> Result<u64, String> {
        self.machine.symbol(self.core, name).ok_or_else(|| format!("the anisette library has no function {name}"))
    }

    /// Points ADI at the provisioning directory and identifier for one device identity.
    fn select(&mut self, identifier: &[u8; 16]) -> Result<PathBuf, String> {
        let hex: String = identifier.iter().map(|byte| format!("{byte:02x}")).collect();
        let uuid = format!("{}-{}-{}-{}-{}", &hex[..8], &hex[8..12], &hex[12..16], &hex[16..20], &hex[20..]);
        let directory = self.state_dir.join(&uuid);
        std::fs::create_dir_all(&directory).map_err(|error| format!("cannot create {}: {error}", directory.display()))?;
        let set_path = self.function("nf92ngaK92")?;
        check(self.machine.call_with_str(set_path, directory.to_str().ok_or("state path is not UTF-8")?, &[])?)?;
        // Anisette v3 servers use the first 16 characters of the upper-cased UUID as the ADI identifier.
        let short = uuid.to_uppercase()[..16].to_string();
        let set_identifier = self.function("Sph98paBcz")?;
        check(self.machine.call_with_str(set_identifier, &short, &[short.len() as u64])?)?;
        Ok(directory)
    }

    /// Returns the client provisioning data (cpim) and the session to finish with.
    pub fn start_provisioning(&mut self, identifier: &[u8; 16], spim: &[u8]) -> Result<(Vec<u8>, u32), String> {
        self.select(identifier)?;
        let (mut cpim, mut cpim_len, mut session) = (0u64, 0u32, 0u32);
        let start = self.function("rsegvyrt87")?;
        let args = [DSID, spim.as_ptr() as u64, spim.len() as u64, &raw mut cpim as u64, &raw mut cpim_len as u64, &raw mut session as u64];
        check(self.machine.call(start, &args)?)?;
        Ok((Machine::bytes(cpim, cpim_len), session))
    }

    /// Finishes provisioning and returns the provisioning blob (adi.pb).
    pub fn end_provisioning(&mut self, identifier: &[u8; 16], session: u32, ptm: &[u8], tk: &[u8]) -> Result<Vec<u8>, String> {
        let directory = self.select(identifier)?;
        let end = self.function("uv5t6nhkui")?;
        let args = [session as u64, ptm.as_ptr() as u64, ptm.len() as u64, tk.as_ptr() as u64, tk.len() as u64];
        check(self.machine.call(end, &args)?)?;
        std::fs::read(directory.join("adi.pb")).map_err(|error| format!("provisioning produced no adi.pb: {error}"))
    }

    /// Returns (machine ID, one-time password) for a provisioned identity.
    pub fn one_time_password(&mut self, identifier: &[u8; 16], adi_pb: &[u8]) -> Result<(Vec<u8>, Vec<u8>), String> {
        let directory = self.select(identifier)?;
        std::fs::write(directory.join("adi.pb"), adi_pb).map_err(|error| format!("cannot store adi.pb: {error}"))?;
        let (mut mid, mut mid_len, mut otp, mut otp_len) = (0u64, 0u32, 0u64, 0u32);
        let request = self.function("qi864985u0")?;
        let args = [DSID, &raw mut mid as u64, &raw mut mid_len as u64, &raw mut otp as u64, &raw mut otp_len as u64];
        check(self.machine.call(request, &args)?)?;
        Ok((Machine::bytes(mid, mid_len), Machine::bytes(otp, otp_len)))
    }
}
