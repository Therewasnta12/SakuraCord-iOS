//! Generates the Generated folders of iOS/Sources/SakuraCordCore and iOS/Sources/SakuraCord from the
//! macOS app's sources.
//!
//! The iPhone build compiles the real macOS app. Sources/AppKit implements the AppKit
//! API on UIKit; this tool handles the few differences that are pure syntax, and
//! iOS/Overrides/<relative path> replaces a macOS file outright where the platforms
//! genuinely differ. Files are only rewritten when their content changes, so
//! incremental builds stay incremental.

mod debug_rules;
mod file_rules;
mod modules;
mod rule;
mod rules;
mod split;
mod warning_fixes;

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::{fs, io, thread};

use rule::{CompiledRule, Rule};
use split::Module;

const FOLDERS: [&str; 5] = ["App", "Models", "Services", "Support", "Views"];

/// Mac-only screens with nothing on iOS that opens them.
const MAC_ONLY: [&str; 1] = [
    // Pull request builds install through Sparkle, which a sideloaded app doesn't have.
    "Views/Settings/PullRequestBuildBrowser.swift",
];

static REMOVED_IMPORTS: Rule =
    rule::text(r"(?m)^(@preconcurrency )?import (Sparkle|ServiceManagement)\n", "");

fn main() -> io::Result<()> {
    let ios = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..").canonicalize()?;
    // An optional folder to write to instead, for comparing two versions of the rules.
    let out = std::env::args_os()
        .nth(1)
        .map_or_else(|| ios.join("Sources"), PathBuf::from);
    let mac = ios.join("../macOS/Sources/SakuraCord");
    let overrides = ios.join("Overrides");

    let mut sources = Vec::new();
    for folder in FOLDERS {
        swift_files(&mac.join(folder), &mut sources)?;
    }
    let relatives: Vec<&Path> = sources
        .iter()
        .map(|source| source.strip_prefix(&mac).expect("sources are inside the macOS folder"))
        .filter(|relative| !MAC_ONLY.iter().any(|skipped| *relative == Path::new(skipped)))
        .collect();

    let core = out.join("SakuraCordCore/Generated");
    let app = out.join("SakuraCord/Generated");
    let metal = app.join("MetalSources.swift");
    write_if_changed(&metal, &metal_sources(&mac)?)?;

    let transformer = Transformer::new();
    let workers = thread::available_parallelism()?.get();
    let mut expected = HashSet::from([metal]);
    thread::scope(|scope| -> io::Result<()> {
        let handles: Vec<_> = (0..workers)
            .map(|worker| {
                let files = relatives.iter().skip(worker).step_by(workers);
                let (transformer, mac, overrides, core, app) = (&transformer, &mac, &overrides, &core, &app);
                scope.spawn(move || -> io::Result<Vec<PathBuf>> {
                    let mut written = Vec::new();
                    for relative in files {
                        let replacement = overrides.join(relative);
                        let text = if replacement.exists() {
                            read(&replacement)?.replace("import AppKit\n", "import AppKitShim\n")
                        } else {
                            let name = relative.file_name().and_then(|name| name.to_str());
                            transformer.transform(&read(&mac.join(relative))?, name.unwrap_or_default())
                        };
                        for (module, text) in split::by_module(relative, text) {
                            let path = match module {
                                Module::Core => core.join(relative),
                                Module::App => app.join(relative),
                            };
                            write_if_changed(&path, &text)?;
                            written.push(path);
                        }
                    }
                    Ok(written)
                })
            })
            .collect();
        for handle in handles {
            expected.extend(handle.join().expect("a sync worker panicked")?);
        }
        Ok(())
    })?;

    let mut generated = Vec::new();
    swift_files(&core, &mut generated)?;
    swift_files(&app, &mut generated)?;
    for file in generated.iter().filter(|file| !expected.contains(*file)) {
        fs::remove_file(file)?;
    }
    Ok(())
}

struct Transformer {
    removed_imports: CompiledRule,
    rules: Vec<CompiledRule>,
}

impl Transformer {
    fn new() -> Self {
        Self {
            removed_imports: REMOVED_IMPORTS.compile(),
            rules: rules::RULES.iter().map(Rule::compile).collect(),
        }
    }

    fn transform(&self, source: &str, name: &str) -> String {
        let mut text = self.removed_imports.apply(source);
        for table in [file_rules::FILE_RULES, debug_rules::SEND_TRANSITION_DEBUG_RULES] {
            for rule in entries(table, name) {
                text = rule.compile().apply(&text);
            }
        }
        for rule in &self.rules {
            text = rule.apply(&text);
        }
        text = text.replace("__KEEP", "");
        for (old, new) in entries(warning_fixes::WARNING_FIXES, name) {
            if !text.contains(old) {
                println!("warning fix no longer matches in {name}: {old:?}");
            }
            text = text.replace(old, new);
        }
        // SwiftUI re-exports AppKit on macOS, so files may rely on it implicitly.
        format!("import AppKitShim\n{text}")
    }
}

fn entries<T>(table: &'static [(&str, &[T])], name: &str) -> &'static [T] {
    table.iter().find(|(file, _)| *file == name).map_or(&[], |(_, entries)| entries)
}

fn metal_sources(mac: &Path) -> io::Result<String> {
    let mut body = String::new();
    for (name, file) in [("signInLight", "SignInLight.metal"), ("welcomePetals", "WelcomePetals.metal")] {
        let source = read(&mac.join("Resources").join(file))?;
        body += &format!("    static let {name} = #\"\"\"\n{source}\n\"\"\"#\n");
    }
    Ok(format!("enum SakuraMetalSources {{\n{body}}}\n"))
}

fn swift_files(folder: &Path, files: &mut Vec<PathBuf>) -> io::Result<()> {
    for entry in fs::read_dir(folder)? {
        let path = entry?.path();
        if path.is_dir() {
            swift_files(&path, files)?;
        } else if path.extension().is_some_and(|extension| extension == "swift") {
            files.push(path);
        }
    }
    Ok(())
}

fn read(path: &Path) -> io::Result<String> {
    let text = fs::read_to_string(path)
        .map_err(|error| io::Error::new(error.kind(), format!("{}: {error}", path.display())))?;
    Ok(text.replace("\r\n", "\n"))
}

fn write_if_changed(path: &Path, text: &str) -> io::Result<()> {
    if fs::read(path).is_ok_and(|current| current == text.as_bytes()) {
        return Ok(());
    }
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::write(path, text)
}
