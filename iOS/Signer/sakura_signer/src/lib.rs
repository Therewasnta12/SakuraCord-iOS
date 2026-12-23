//! Re-signs and reinstalls the app from inside the app: Apple ID sign-in, signing and install come from the
//! `isideload` crate; the anisette data Apple requires comes from a loopback server backed by Apple's own
//! library running in the interpreter here.

pub mod a64;
pub mod adi;
mod download;
mod elf;
mod icon;
pub mod machine;
pub mod server;
mod simd;

use isideload::anisette::remote_v3::RemoteV3AnisetteProvider;
use isideload::auth::apple_account::{AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse};
use isideload::dev::developer_session::DeveloperSession;
use isideload::sideload::SideloaderBuilder;
use isideload::sideload::cert_identity::CertificateIdentity;
use isideload::util::callbacks::{ExtensionsBehaviorCallbackBox, MaxCertsCallbackBox};
use isideload::util::fs_storage::FsStorage;
use serde_json::{Value, json};
use std::ffi::{CStr, CString, c_char, c_void};
use std::path::PathBuf;
use std::sync::Arc;

/// Receives a JSON event and may answer with a `malloc`ed string (freed here), or NULL.
pub type Callback = extern "C" fn(context: *mut c_void, event: *const c_char) -> *mut c_char;

struct Host {
    callback: Callback,
    context: *mut c_void,
}
// The embedding app promises its callback may be called from any thread.
unsafe impl Send for Host {}
unsafe impl Sync for Host {}

impl Host {
    fn send(&self, event: Value) -> Option<String> {
        let event = CString::new(event.to_string()).ok()?;
        let reply = (self.callback)(self.context, event.as_ptr());
        if reply.is_null() {
            return None;
        }
        let text = unsafe { CStr::from_ptr(reply) }.to_string_lossy().into_owned();
        unsafe { libc::free(reply.cast()) };
        Some(text)
    }

    fn progress(&self, message: &str, fraction: f32) {
        self.send(json!({ "type": "progress", "message": message, "fraction": fraction }));
    }

    /// A download stage, with its bytes so the app can show how far along it is.
    fn download(&self, message: &str, received: u64, total: Option<u64>) {
        self.send(json!({ "type": "download", "message": message, "received": received, "total": total }));
    }
}

#[derive(serde::Deserialize)]
struct Request {
    apple_id: String,
    password: String,
    /// The release's IPA, downloaded here.
    ipa_url: String,
    /// Shown while the IPA downloads, such as the release's name.
    title: String,
    /// The pairing file, certificate (DER) and PKCS#1 private key, passed as bytes from the app's Keychain so none
    /// of them is ever written to disk.
    pairing: Vec<u8>,
    certificate: Vec<u8>,
    private_key: Vec<u8>,
    /// Holds libstoreservicescore.so and libCoreADI.so, downloaded on the first on-device anisette run.
    library_dir: PathBuf,
    /// Receives the anisette state.
    state_dir: PathBuf,
    /// The team the installed copy was signed for; the bundle ID carries it, so another team would install a second copy.
    installed_team: Option<String>,
    /// The phone's own address as seen through the loopback VPN.
    device_address: std::net::IpAddr,
    /// Public anisette v3 servers, tried in order; empty runs the loopback one, which Apple currently refuses.
    #[serde(default)]
    anisette_urls: Vec<String>,
    /// The user's own icon, added to the release before it is signed.
    #[serde(default)]
    icon_dir: Option<PathBuf>,
    /// Only checks the Apple ID; the release and signing files are left empty.
    #[serde(default)]
    sign_in_only: bool,
}

fn report(error: impl std::fmt::Display) -> String {
    error.to_string()
}

/// Leads the error chain with what most likely went wrong, in the user's terms; the chain stays below for reports.
fn explain(cause: &str, error: impl std::fmt::Display) -> String {
    format!("{cause}\n\n{error}")
}

/// What most likely stopped the sign-in. Provisioning registers this device with Apple before the Apple ID is
/// sent at all, and a connection failure says nothing about the password, so only the rest blames it.
fn login_cause(error: &str) -> &'static str {
    if error.contains("-29003") {
        "Apple refused this device's sign-in registration (error -29003, \"possible environment mismatch\"). Apple no longer accepts the library the on-device anisette server relies on, so retrying or resetting won't help. Choose a public anisette server in the Built-in Signer settings."
    } else if error.contains("-29004") {
        "Apple refused the sign-in data before checking your password. Tap Reset Sign-in Data and try again, or choose another anisette server."
    } else if error.contains("anisette") {
        "The anisette server didn't give sign-in data Apple accepts, before your Apple ID was checked. Your password, VPN and pairing file aren't the cause. Choose another anisette server, or try Reset Sign-in Data."
    } else if ["error sending request", "timed out", "dns error", "connection refused", "connection reset"].iter().any(|text| error.contains(text)) {
        "Couldn't reach Apple. Check your internet connection and try again."
    } else {
        "Apple didn't sign you in. Check your Apple ID email and password."
    }
}

/// Signs in, asking for a verification code if Apple wants one. The server must outlive the account's use.
async fn sign_in(request: &Request, host: &Arc<Host>) -> Result<(AppleAccount, Option<server::AnisetteServer>), String> {
    if request.anisette_urls.is_empty() {
        download::libraries(&request.library_dir, host).await?;
    }

    host.progress("Signing in to Apple", 0.0);
    // Held until this function returns, which shuts the loopback server down.
    let (_server, anisette_urls) = if request.anisette_urls.is_empty() {
        let adi = adi::Adi::new(&request.library_dir, &request.state_dir.join("anisette"))?;
        let server = server::AnisetteServer::start(adi).await.map_err(|error| format!("cannot start the anisette server: {error}"))?;
        let url = server.url.clone();
        (Some(server), vec![url])
    } else {
        (None, request.anisette_urls.clone())
    };
    let two_factor_host = host.clone();
    let two_factor = move |params: TwoFactorCallbackParams| {
        let number = params.numbers.iter().find(|number| Some(number.id) == params.selected_number_id).map(|number| number.number_with_dial_code.clone());
        let numbers: Vec<Value> = params.numbers.iter().map(|number| json!({ "id": number.id, "number": number.number_with_dial_code })).collect();
        let reply = two_factor_host.send(json!({ "type": "two_factor", "sms": params.sms, "number": number, "numbers": numbers, "error": params.last_error }));
        // The app answers with a code, "devices", or "sms:<id>" to have the code sent somewhere else.
        std::future::ready(Ok(match reply.as_deref() {
            Some("devices") => TwoFactorCallbackResponse::SendToDevices,
            Some(reply) if let Some(id) = reply.strip_prefix("sms:").and_then(|id| id.parse().ok()) => TwoFactorCallbackResponse::SendSms(id),
            Some(code) if !code.is_empty() => TwoFactorCallbackResponse::SubmitCode(code.to_string()),
            _ => TwoFactorCallbackResponse::Abort,
        }))
    };
    let mut account = None;
    for (index, url) in anisette_urls.iter().enumerate() {
        let anisette = RemoteV3AnisetteProvider::new(url, Box::new(FsStorage::new(request.state_dir.clone())), "0".to_string()).map_err(report)?;
        match AppleAccount::builder(&request.apple_id).anisette_provider(anisette).login(&request.password, two_factor.clone()).await {
            Ok(signed_in) => {
                account = Some(signed_in);
                break;
            }
            // Public servers go down often; one that can't be reached or is refused fails before the Apple ID is checked.
            Err(error) if error.to_string().contains("anisette") && index + 1 < anisette_urls.len() => continue,
            Err(error) => {
                let error = error.to_string();
                return Err(explain(login_cause(&error), error));
            }
        }
    }
    Ok((account.ok_or("No anisette server is set.")?, _server))
}

async fn resign(request: Request, host: Arc<Host>) -> Result<(), String> {
    // isideload's HTTP client is built without a TLS provider and expects ring to be installed.
    #[allow(deprecated)]
    let _ = rustls::crypto::ring::default_provider().install_default();
    let _ = isideload::init();

    if request.sign_in_only {
        return sign_in(&request, &host).await.map(drop);
    }

    // Checked first, so a bad file is reported before the user is asked for a code.
    let identity = CertificateIdentity::from_imported(&request.certificate, &request.private_key)
        .map_err(|error| explain("The imported certificate can't be used. Import the .p12 again.", error))?;
    if let Some(installed) = &request.installed_team
        && identity.team_id().as_ref() != Some(installed)
    {
        return Err(format!(
            "This copy of SakuraCord was signed by team {installed}, but the .p12 belongs to team {}. Import a certificate from the Apple ID that signed it, or delete the app and install again.",
            identity.team_id().unwrap_or_else(|| "unknown".to_string())
        ));
    }
    let pairing_file = idevice::pairing_file::PairingFile::from_bytes(&request.pairing)
        .map_err(|error| explain("The pairing file can't be read. Import it again.", error))?;

    let ipa = Temporary(std::env::temp_dir().join("SakuraCord.ipa"));
    download::fetch(&request.ipa_url, &ipa.0, &format!("Downloading {}", request.title), &host).await?;
    let unpacked = Temporary(std::env::temp_dir().join("SakuraCordUnpacked"));
    let app = match &request.icon_dir {
        Some(icons) => icon::add(&ipa.0, icons, &unpacked.0).map_err(|error| explain("Your custom icon couldn't be added. Remove it in Appearance settings and try again.", error))?,
        None => ipa.0.clone(),
    };

    let (mut account, _server) = sign_in(&request, &host).await?;
    let session = DeveloperSession::from_account(&mut account).await.map_err(report)?;

    let device = idevice::provider::TcpProvider { addr: request.device_address, scope_id: None, pairing_file, label: "SakuraCord".to_string() };
    let mut sideloader = SideloaderBuilder::<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>::new(session, request.apple_id.clone())
        .identity(identity)
        .storage(Box::new(FsStorage::new(request.state_dir.clone())))
        .machine_name("SakuraCord".to_string())
        .build();

    host.progress("Checking your certificate", 0.2);
    let progress_host = host.clone();
    // isideload reports 0.1 with a certificate, 0.15 with app IDs, 0.2 with a profile and 0.3 once signed;
    // installing reports nothing further, so each value names the stage that starts next.
    let progress = move |fraction: f32| {
        let stage = match fraction {
            f if f < 0.2 => "Registering the app",
            f if f < 0.3 => "Signing",
            _ => "Installing",
        };
        progress_host.progress(stage, 0.2 + 0.8 * fraction);
        std::future::ready(())
    };
    sideloader.install_app(&device, app, false, Some(progress), None).await.map_err(|error| {
        let error = error.to_string();
        // isideload asks the phone for its name and UDID before anything else, then signs, then installs.
        let cause = if error.contains("The imported certificate") {
            "Your .p12 certificate can't sign for this Apple ID."
        } else if error.contains("Failed to connect to device lockdown") {
            "Couldn't reach this iPhone. Check that LocalDevVPN is connected."
        } else if error.contains("lockdown session") || error.contains("pairing file") {
            "This iPhone didn't accept the pairing file. Import one made for this iPhone."
        } else if error.contains("Failed to install app on device") {
            "The update was signed but couldn't be installed. Check that LocalDevVPN is connected."
        } else {
            "Apple's developer service refused to sign the update."
        };
        explain(cause, error)
    })?;
    Ok(())
}

fn into_c(result: Result<(), String>) -> *mut c_char {
    match result {
        Ok(()) => std::ptr::null_mut(),
        Err(message) => CString::new(message.replace('\0', " ")).map(CString::into_raw).unwrap_or(std::ptr::null_mut()),
    }
}

/// The downloaded IPA or its unpacked folder, removed however the run ends.
struct Temporary(PathBuf);

impl Drop for Temporary {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0).or_else(|_| std::fs::remove_dir_all(&self.0));
    }
}

/// Downloads the IPA, signs it with the imported certificate and installs it. Blocks until done. Returns NULL on
/// success, otherwise an error message to release with `sakura_signer_free`.
///
/// # Safety
/// `request` must be a NUL-terminated JSON string; `callback` must be callable from any thread until this returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sakura_signer_run(request: *const c_char, callback: Callback, context: *mut c_void) -> *mut c_char {
    let host = Arc::new(Host { callback, context });
    let text = unsafe { CStr::from_ptr(request) }.to_string_lossy().into_owned();
    let outcome = std::panic::catch_unwind(move || {
        let request: Request = serde_json::from_str(&text).map_err(|error| format!("invalid request: {error}"))?;
        let runtime = tokio::runtime::Builder::new_multi_thread().enable_all().build().map_err(|error| error.to_string())?;
        runtime.block_on(resign(request, host))
    });
    into_c(outcome.unwrap_or_else(|_| Err("the signer crashed".to_string())))
}

/// # Safety
/// `message` must come from one of this library's functions and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sakura_signer_free(message: *mut c_char) {
    if !message.is_null() {
        drop(unsafe { CString::from_raw(message) });
    }
}

#[cfg(test)]
mod tests {
    use super::login_cause;

    #[test]
    fn sign_in_failures_blame_the_right_thing() {
        assert!(login_cause("Auth error -29004: possible environment mismatch").contains("before checking your password"));
        assert!(login_cause("Failed to get anisette data for login: 401").contains("another anisette server"));
        assert!(login_cause("Failed to get anisette data for login: HTTP 401 ... <integer>-29003</integer>").contains("public anisette server"));
        assert!(login_cause("error sending request for url (https://gsa.apple.com)").contains("internet connection"));
        assert!(login_cause("Failed to log in to Apple ID: bad credentials").contains("email and password"));
    }
}
