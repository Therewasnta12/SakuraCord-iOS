use std::path::Path;

use crate::modules::{APP_FILES, SPLIT_FILES};

#[derive(Clone, Copy, PartialEq)]
pub enum Module {
    Core,
    App,
}

const KINDS: [&str; 11] = [
    "class", "struct", "enum", "protocol", "actor", "extension", "typealias", "func", "let", "var", "macro",
];

/// The text each module compiles for a file: all of it for one, or its declarations shared between both.
pub fn by_module(file: &Path, text: String) -> Vec<(Module, String)> {
    if APP_FILES.iter().any(|app| file == Path::new(app)) {
        return vec![(Module::App, importing_core(&text))];
    }
    let Some((_, kept)) = SPLIT_FILES.iter().find(|(split, _)| file == Path::new(split)) else {
        return vec![(Module::Core, text)];
    };
    let (imports, declarations) = declarations(&text);
    for name in *kept {
        let found = declarations.iter().any(|(declared, _)| declared == name);
        assert!(found, "{} no longer declares {name}; update modules.rs", file.display());
    }
    let part = |module| {
        declarations
            .iter()
            .filter(|(name, _)| kept.contains(&name.as_str()) == (module == Module::Core))
            .fold(imports.clone(), |text, (_, body)| text + body)
    };
    vec![(Module::Core, part(Module::Core)), (Module::App, importing_core(&part(Module::App)))]
}

/// The app sees the core's internal declarations, so the shared sources need no access modifiers.
fn importing_core(text: &str) -> String {
    format!("@testable import SakuraCordCore\n{text}")
}

/// Everything before the first declaration, then each top-level declaration as ("struct Name", source).
/// Relies on the sources' formatting: a declaration's body is indented and its closing bracket is not.
fn declarations(text: &str) -> (String, Vec<(String, String)>) {
    let mut imports = String::new();
    let mut found = Vec::new();
    let mut body = String::new();
    let mut name = None;
    for line in text.split_inclusive('\n') {
        if name.is_none() && line.contains("import ") && !line.starts_with([' ', '/']) {
            imports += &std::mem::take(&mut body);
            imports += line;
            continue;
        }
        body += line;
        let declared = declared_name(line);
        let closes_declaration = line.starts_with(['}', ')', ']']);
        if declared.is_none() && !closes_declaration {
            continue;
        }
        name = name.or(declared);
        let opens = line.matches(['{', '(', '[']).count();
        let closes = line.matches(['}', ')', ']']).count();
        let ends = if closes_declaration { closes > opens } else { closes == opens };
        if ends && let Some(name) = name.take() {
            found.push((name, std::mem::take(&mut body)));
        }
    }
    assert!(body.trim().is_empty(), "unfinished top-level declaration:\n{body}");
    (imports, found)
}

fn declared_name(line: &str) -> Option<String> {
    if line.starts_with([' ', '/']) {
        return None;
    }
    let mut words = line.split_whitespace();
    let kind = words.find(|word| KINDS.contains(word))?;
    let name = words.next()?.split([':', '<', '(', '{', ',']).next()?;
    Some(format!("{kind} {name}"))
}

#[cfg(test)]
mod tests {
    use super::declarations;

    #[test]
    fn splits_without_losing_text() {
        let imports = "import SwiftUI\n";
        let parts = [
            ("struct A", "\n/// Doc.\n@MainActor\nstruct A<T>: View {\n    var b = 1\n}\n"),
            ("let c", "\nprivate let c = [1]\n"),
            ("func d", "\nfunc d(\n    e: Int\n) -> Int {\n    e\n}\n"),
            ("extension F.G", "\nextension F.G {\n#if DEBUG\n    func h() {}\n#endif\n}\n"),
        ];
        let text = parts.iter().fold(imports.to_owned(), |text, (_, body)| text + body);
        let expected: Vec<_> = parts.map(|(name, body)| (name.to_owned(), body.to_owned())).into();
        assert_eq!(declarations(&text), (imports.to_owned(), expected));
    }
}
