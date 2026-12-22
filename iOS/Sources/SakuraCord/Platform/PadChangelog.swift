@testable import SakuraCordCore
import SwiftUI

/// A release's notes in two forms: Simple is Features and Bugs in plain sentences, Advanced is every pull request.
///
/// Notes written by hand under "Features" and "Bugs" headings are used as they are for Simple. Otherwise Simple is
/// sorted out of GitHub's generated "What's Changed" list, leaving out build repairs and changelog edits.
struct PadChangelog {
    struct Section: Identifiable {
        let title: String
        let items: [String]
        var id: String { title }
    }

    struct Entry: Identifiable {
        let title: String
        let number: Int?
        let author: String?
        var id: String { "\(number ?? 0)-\(title)" }
    }

    let simple: [Section]
    let advanced: [Entry]
    let compareURL: URL?

    init(body: String?) {
        // Notes edited on GitHub's website end lines with "\r\n", which Swift counts as one Character, not a "\n".
        let lines = (body ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        compareURL = (body ?? "").firstMatch(of: #/https:\/\/github\.com\/\S+\/compare\/\S+/#).flatMap { URL(string: String($0.0)) }

        var written: [String: [String]] = [:]
        var plain: [Entry] = []
        var generated: [Entry] = []
        var heading: String?
        for line in lines {
            if let match = line.firstMatch(of: #/^#{1,4}\s+(.+?)\s*$/#) {
                heading = Self.group(String(match.1))
            } else if let match = line.firstMatch(of: #/^\s*[*-]\s+(.+?)\s*$/#) {
                let text = String(match.1)
                if let pull = text.firstMatch(of: #/^(.+?)\s+by\s+@(\S+)\s+in\s+\S*?\/pull\/(\d+)$/#) {
                    generated.append(Entry(title: String(pull.1), number: Int(pull.3), author: String(pull.2)))
                } else {
                    plain.append(Entry(title: text, number: nil, author: nil))
                    if let heading, heading == "features" || heading == "bugs" { written[heading, default: []].append(text) }
                }
            }
        }
        advanced = generated.isEmpty ? plain : generated

        let features = written["features", default: []]
        let bugs = written["bugs", default: []]
        let sorted: ([String], [String])
        if !features.isEmpty || !bugs.isEmpty {
            sorted = (features, bugs)
        } else {
            let relevant = advanced.filter { !Self.isMaintenance($0.title) }.map(\.title)
            sorted = (relevant.filter { !Self.isBugFix($0) }, relevant.filter(Self.isBugFix))
        }
        simple = [Section(title: "Features", items: sorted.0), Section(title: "Bugs", items: sorted.1)].filter { !$0.items.isEmpty }
    }

    /// The first `limit` Simple items across both sections, and how many were left out.
    func limitedSimple(_ limit: Int) -> (sections: [Section], hidden: Int) {
        var remaining = limit
        var sections: [Section] = []
        for section in simple where remaining > 0 {
            sections.append(Section(title: section.title, items: Array(section.items.prefix(remaining))))
            remaining -= section.items.count
        }
        return (sections, max(0, -remaining))
    }

    var isEmpty: Bool { simple.isEmpty && advanced.isEmpty }

    private static func group(_ heading: String) -> String {
        let name = heading.lowercased()
        if name.contains("feature") || name.contains("new") && !name.contains("changed") { return "features" }
        if name.contains("bug") || name.contains("fix") { return "bugs" }
        return name.contains("changed") ? "changed" : name
    }

    private static func isMaintenance(_ title: String) -> Bool {
        title.firstMatch(of: #/^(Fix|Repair)\b.*\b(build|IPA)\b/#.ignoresCase()) != nil
            || title.firstMatch(of: #/\bchangelog\b/#.ignoresCase()) != nil
    }

    /// Titles read "Area: what changed"; a fix is recognised by its wording, after any such label.
    private static func isBugFix(_ title: String) -> Bool {
        title.firstMatch(of: #/(^|:\s*)(Fix|Repair|Stop|Don[’']t|No (more|longer|false))\b/#.ignoresCase()) != nil
            || title.firstMatch(of: #/\b(fix(es|ed)?|repair|no longer|no false|stutter|spilling|crash(es)?|clip(s|ping)?)\b/#.ignoresCase()) != nil
    }
}

extension PadRelease {
    var changelog: PadChangelog { PadChangelog(body: body) }
}

/// The notes with a switch between Simple and Advanced; the choice is remembered.
struct PadChangelogView: View {
    let release: PadRelease
    var simpleLimit = Int.max
    @AppStorage("pad.changelog.advanced") private var showsAdvanced = false

    var body: some View {
        let changelog = release.changelog
        VStack(alignment: .leading, spacing: 14) {
            Picker("Detail", selection: $showsAdvanced) {
                Text("Simple").tag(false)
                Text("Advanced").tag(true)
            }
            .pickerStyle(.segmented)
            if changelog.isEmpty {
                if let notes = release.displayNotes { Text(notes).font(.subheadline) } else {
                    Text("This release has no notes.").font(.subheadline).foregroundStyle(.secondary)
                }
            } else if showsAdvanced {
                advanced(changelog)
            } else {
                simple(changelog)
            }
        }
    }

    private func simple(_ changelog: PadChangelog) -> some View {
        let limited = changelog.limitedSimple(simpleLimit)
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(limited.sections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    Text(section.title).font(.headline)
                    ForEach(section.items, id: \.self) { item in
                        Label { Text(item).font(.subheadline) } icon: {
                            Image(systemName: section.title == "Bugs" ? "ladybug" : "sparkle").foregroundStyle(PadAccent.vivid)
                        }
                    }
                }
            }
            if limited.hidden > 0 {
                Text("and \(limited.hidden) more. Choose Advanced for everything.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func advanced(_ changelog: PadChangelog) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(changelog.advanced) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.title).font(.subheadline)
                    Spacer(minLength: 0)
                    if let number = entry.number { Text("#\(number)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                }
            }
            if let url = changelog.compareURL { Link("Full changelog on GitHub", destination: url).font(.footnote) }
        }
    }
}
