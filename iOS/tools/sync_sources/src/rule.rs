use fancy_regex::{Captures, Regex, RegexBuilder};

/// One rewrite: every match of `pattern` becomes `replacement`.
pub struct Rule {
    pattern: &'static str,
    replacement: Replacement,
}

enum Replacement {
    /// Literal text in which `\g<n>` stands for group n, a sequence Swift never contains.
    Text(&'static str),
    With(fn(&Captures) -> String),
}

pub const fn text(pattern: &'static str, replacement: &'static str) -> Rule {
    Rule { pattern, replacement: Replacement::Text(replacement) }
}

pub const fn with(pattern: &'static str, replacement: fn(&Captures) -> String) -> Rule {
    Rule { pattern, replacement: Replacement::With(replacement) }
}

pub struct CompiledRule {
    regex: Regex,
    replacement: &'static Replacement,
}

impl Rule {
    pub fn compile(&'static self) -> CompiledRule {
        // Lookaheads over whole files exceed the default backtracking limit.
        let regex = RegexBuilder::new(self.pattern)
            .backtrack_limit(usize::MAX)
            .build()
            .unwrap_or_else(|error| panic!("invalid rule {:?}: {error}", self.pattern));
        CompiledRule { regex, replacement: &self.replacement }
    }
}

impl CompiledRule {
    pub fn apply(&self, source: &str) -> String {
        self.regex
            .replace_all(source, |captures: &Captures| match self.replacement {
                Replacement::Text(template) => expand(template, captures),
                Replacement::With(replace) => replace(captures),
            })
            .into_owned()
    }
}

fn expand(template: &str, captures: &Captures) -> String {
    let mut parts = template.split(r"\g<");
    let mut result = parts.next().unwrap_or_default().to_owned();
    for part in parts {
        let (group, rest) = part.split_once('>').expect("unterminated group reference");
        let group: usize = group.parse().expect("group references are numbers");
        result.push_str(captures.get(group).map_or("", |matched| matched.as_str()));
        result.push_str(rest);
    }
    result
}
