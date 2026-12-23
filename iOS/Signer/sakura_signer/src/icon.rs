//! Adds the user's own app icon to a release. iOS only switches to icons the signed bundle declares, so it has to go
//! in before signing.

use plist::{Dictionary, Value};
use std::fs;
use std::path::{Path, PathBuf};

const FILES: [&str; 2] = ["CustomIcon60x60@2x.png", "CustomIcon60x60@3x.png"];

/// Unpacks `ipa` into `unpacked` and declares the icon in `icons` as an alternate named "Custom".
pub fn add(ipa: &Path, icons: &Path, unpacked: &Path) -> Result<PathBuf, String> {
    // A run that was killed leaves its folder behind.
    let _ = fs::remove_dir_all(unpacked);
    let file = fs::File::open(ipa).map_err(|error| error.to_string())?;
    zip::ZipArchive::new(file).and_then(|mut archive| archive.extract(unpacked)).map_err(|error| error.to_string())?;
    let app = fs::read_dir(unpacked.join("Payload"))
        .map_err(|error| error.to_string())?
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .find(|path| path.extension().is_some_and(|extension| extension == "app"))
        .ok_or("the release has no app in it")?;
    for name in FILES {
        fs::copy(icons.join(name), app.join(name)).map_err(|error| format!("{name}: {error}"))?;
    }
    let info = app.join("Info.plist");
    let mut plist = Value::from_file(&info).map_err(|error| error.to_string())?;
    declare(&mut plist).ok_or("the release's Info.plist has an unexpected shape")?;
    plist.to_file_binary(&info).map_err(|error| error.to_string())?;
    Ok(app)
}

/// The named dictionary inside `parent`, created if missing.
fn child<'a>(parent: &'a mut Dictionary, key: &str) -> Option<&'a mut Dictionary> {
    if !parent.contains_key(key) {
        parent.insert(key.to_string(), Value::Dictionary(Dictionary::new()));
    }
    parent.get_mut(key)?.as_dictionary_mut()
}

fn declare(info: &mut Value) -> Option<()> {
    let alternates = child(child(info.as_dictionary_mut()?, "CFBundleIcons")?, "CFBundleAlternateIcons")?;
    let mut icon = Dictionary::new();
    icon.insert("CFBundleIconFiles".to_string(), Value::Array(vec![Value::String("CustomIcon60x60".to_string())]));
    alternates.insert("Custom".to_string(), Value::Dictionary(icon));
    Some(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn custom_icon_joins_the_compiled_ones() {
        let mut info = Value::Dictionary(Dictionary::new());
        let icons = child(info.as_dictionary_mut().unwrap(), "CFBundleIcons").unwrap();
        child(icons, "CFBundlePrimaryIcon").unwrap();
        child(child(icons, "CFBundleAlternateIcons").unwrap(), "SakuraCord").unwrap();

        declare(&mut info).unwrap();

        let icons = info.as_dictionary().unwrap()["CFBundleIcons"].as_dictionary().unwrap();
        let alternates = icons["CFBundleAlternateIcons"].as_dictionary().unwrap();
        assert!(icons.contains_key("CFBundlePrimaryIcon"));
        assert!(alternates.contains_key("SakuraCord") && alternates.contains_key("Custom"));
    }
}
