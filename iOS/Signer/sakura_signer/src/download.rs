//! Fetches the update's IPA and, for the on-device anisette server, Apple's library, with progress for the app.

use crate::Host;
use std::path::Path;
use std::time::{Duration, Instant};
use tokio::io::AsyncWriteExt;

/// Apple Music for Android carries the only copy of Apple's anisette library that can be run outside Apple's own systems.
const APPLE_MUSIC_APK: &str = "https://apps.mzstatic.com/content/android-apple-music-apk/applemusic.apk";
const LIBRARIES: [&str; 2] = ["libstoreservicescore.so", "libCoreADI.so"];

enum Failure {
    Network(reqwest::Error),
    File(std::io::Error),
}

impl From<reqwest::Error> for Failure {
    fn from(error: reqwest::Error) -> Self {
        Failure::Network(error)
    }
}

impl From<std::io::Error> for Failure {
    fn from(error: std::io::Error) -> Self {
        Failure::File(error)
    }
}

/// Downloads `url` to `destination`, reporting `stage` with bytes received. A dropped connection is tried once more.
pub async fn fetch(url: &str, destination: &Path, stage: &str, host: &Host) -> Result<(), String> {
    let result = match attempt(url, destination, stage, host).await {
        Err(Failure::Network(error)) if error.is_connect() || error.is_timeout() || error.is_body() => {
            attempt(url, destination, stage, host).await
        }
        result => result,
    };
    result.map_err(|failure| match failure {
        Failure::Network(error) if error.is_status() => crate::explain("The server didn't send the download. Try again in a few minutes.", error),
        Failure::Network(error) => crate::explain("No connection while downloading. Check your internet and try again.", error),
        Failure::File(error) => crate::explain("The download couldn't be saved. Free up some storage and try again.", error),
    })
}

async fn attempt(url: &str, destination: &Path, stage: &str, host: &Host) -> Result<(), Failure> {
    let client = reqwest::Client::builder().connect_timeout(Duration::from_secs(30)).read_timeout(Duration::from_secs(60)).build()?;
    let mut response = client.get(url).send().await?.error_for_status()?;
    let total = response.content_length();
    // Written under another name and moved into place, so a run cut short leaves no truncated file behind.
    let partial = destination.with_extension("part");
    let mut file = tokio::fs::File::create(&partial).await?;
    let (mut received, mut reported) = (0u64, Instant::now());
    host.download(stage, received, total);
    while let Some(chunk) = response.chunk().await? {
        file.write_all(&chunk).await?;
        received += chunk.len() as u64;
        if reported.elapsed() > Duration::from_millis(250) {
            host.download(stage, received, total);
            reported = Instant::now();
        }
    }
    file.flush().await?;
    Ok(tokio::fs::rename(&partial, destination).await?)
}

/// Puts Apple's two anisette libraries in `directory`, downloading Apple Music once if they aren't there yet.
pub async fn libraries(directory: &Path, host: &Host) -> Result<(), String> {
    if LIBRARIES.iter().all(|name| directory.join(name).exists()) {
        return Ok(());
    }
    let apk = std::env::temp_dir().join("applemusic.apk");
    fetch(APPLE_MUSIC_APK, &apk, "Downloading Apple's sign-in library (first run only)", host).await?;
    let result = extract(&apk, directory);
    let _ = std::fs::remove_file(&apk);
    result
}

fn extract(apk: &Path, directory: &Path) -> Result<(), String> {
    let file = std::fs::File::open(apk).map_err(|error| format!("cannot open the download: {error}"))?;
    let mut archive = zip::ZipArchive::new(file).map_err(|error| format!("the download is not a valid archive: {error}"))?;
    std::fs::create_dir_all(directory).map_err(|error| error.to_string())?;
    for name in LIBRARIES {
        let mut entry = archive.by_name(&format!("lib/arm64-v8a/{name}")).map_err(|error| format!("{name} is not in the download: {error}"))?;
        let partial = directory.join(format!("{name}.part"));
        let mut output = std::fs::File::create(&partial).map_err(|error| error.to_string())?;
        std::io::copy(&mut entry, &mut output).map_err(|error| error.to_string())?;
        std::fs::rename(&partial, directory.join(name)).map_err(|error| error.to_string())?;
    }
    Ok(())
}
