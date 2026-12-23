import Foundation

/// Removes credentials, addresses and anything that could be message text before a log line is shown or sent.
nonisolated enum PadBugReportScrubber {
    private static let rules: [(pattern: String, replacement: String)] = [
        // Headers and content fields take the rest of the line: their values hold spaces.
        (#"(?i)\b(authorization|set-cookie|cookie|x-super-properties)\b["']?\s*[:=].*"#, "$1: [redacted]"),
        (#"(?i)\b(content|body|message[_ ]?text)\b["']?\s*[:=].*"#, "$1: [redacted]"),
        (#"(?i)(token|api[_-]?key|secret|password|session[_-]?id)(["']?\s*[:=]\s*["']?)[^\s"',&}]+"#, "$1$2[redacted]"),
        (#"(?i)\b(bearer|bot)\s+[\w.~+/=-]{8,}"#, "$1 [redacted]"),
        (#"[\w.%+-]+(@|%40)[\w-]+(\.[\w-]+)+"#, "[email]"),
        (#"((?:https?|wss?)://[^\s?#]+)[?#]\S+"#, "$1"),
        (#"[\w-]{20,}\.[\w-]{5,}\.[\w-]{20,}"#, "[redacted]"),
        (#"(mfa\.|gh[pousr]_|github_pat_|sk-|eyJ)[\w.-]{10,}"#, "[redacted]"),
        (#"[\w+=-]{32,}"#, "[redacted]"),
        // Account, channel and message identifiers.
        (#"\b\d{17,20}\b"#, "[id]"),
        // Quoted text is where names and message text end up.
        (#""[^"]*"|“[^”]*”"#, "[quoted]")
    ]

    static func scrub(_ line: String) -> String {
        // One line first, so a redaction that runs to the end of the line covers the whole entry.
        rules.reduce(line.replacingOccurrences(of: "\n", with: " ")) { text, rule in
            text.replacingOccurrences(of: rule.pattern, with: rule.replacement, options: .regularExpression)
        }
    }
}
