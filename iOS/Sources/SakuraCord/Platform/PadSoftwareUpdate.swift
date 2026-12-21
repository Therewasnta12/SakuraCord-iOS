import BackgroundTasks
import SwiftUI
import UserNotifications

struct PadRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let size: Int
        let browserDownloadUrl: URL
    }

    let tagName: String
    let name: String?
    let htmlUrl: URL
    let body: String?
    let publishedAt: Date?
    let assets: [Asset]

    private var ipaAsset: Asset? { assets.first { $0.name.hasSuffix(".ipa") } }
    var ipa: URL? { ipaAsset?.browserDownloadUrl }
    var ipaSize: Int? { ipaAsset?.size }
    var title: String { name ?? tagName }

    /// The notes as inline Markdown: the HTML markers are dropped, and the headings and bullets GitHub
    /// generates, which inline parsing would show as raw "##" and "*", become bold lines and dots.
    var displayNotes: AttributedString? {
        let lines = (body ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).compactMap { line -> String? in
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("<!--"), text.hasSuffix("-->") { return nil }
            if let heading = text.firstMatch(of: #/^#+\s+(.+)/#) { return "**\(heading.1)**" }
            if let item = text.firstMatch(of: #/^[*-]\s+(.+)/#) { return "• \(item.1)" }
            return String(line)
        }
        let notes = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !notes.isEmpty else { return nil }
        return (try? AttributedString(markdown: notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(notes)
    }

    /// The release workflow writes `<!-- security-severity: X -->` into the notes; moderate and higher count.
    var fixesSecurityVulnerability: Bool {
        ["moderate", "high", "critical"].contains { body?.contains("<!-- security-severity: \($0) -->") == true }
    }

    static let repository = "Therewasnta12/SakuraCord-iOS"
    // The list, not /releases/latest, because builds are often published as prereleases. GitHub doesn't
    // order the list by publish date (a patch release can sort above a newer one), so pick it here.
    private static let newestURL = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=20")!
    /// Stamped into the IPA by the release workflows; nil for local and per-commit builds.
    static let installedTag = Bundle.main.object(forInfoDictionaryKey: "SakuraCordReleaseTag") as? String

    /// "Beta-5-preview-3" as "Beta 5 Preview 3"; tags are typed by hand, so their case and dashes vary.
    static func versionName(_ tag: String) -> String {
        guard let match = tag.wholeMatch(of: #/beta[- ]?(\d+)(.*)/#.ignoresCase()) else { return tag }
        return "Beta \(match.1)" + match.2.replacing("-", with: " ").capitalized
    }

    /// Recent releases, newest first.
    static func recent() async throws -> [PadRelease] {
        try await fetch([PadRelease].self, from: newestURL).sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
    }

    static func newest() async throws -> PadRelease? { try await recent().first }

    /// The release a build was made from, so it can be signed again without updating.
    static func tagged(_ tag: String) async throws -> PadRelease {
        let path = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        return try await fetch(PadRelease.self, from: URL(string: "https://api.github.com/repos/\(repository)/releases/tags/\(path)")!)
    }

    private static func fetch<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode
        // GitHub allows few unauthenticated requests an hour, and pulling to refresh uses them quickly.
        if status == 403 || status == 429 { throw UpdateCheckError.rateLimited }
        guard status == 200 else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: data)
        } catch is DecodingError {
            throw UpdateCheckError.unreadable
        }
    }
}

enum UpdateCheckError: LocalizedError {
    case rateLimited, unreadable

    var errorDescription: String? {
        switch self {
        case .rateLimited: "GitHub is limiting update checks from this network. Try again in a little while."
        case .unreadable: "GitHub's answer wasn't in the expected form. Try again in a few minutes."
        }
    }
}

/// Posts a local notification when a release newer than this build appears on GitHub, checked on
/// activation and in background app refresh. Without a server there is no remote push to wait for.
enum PadReleaseWatcher {
    static let taskIdentifier = "dev.sakuracord.SakuraCordPad.release-check"
    nonisolated static let releaseURLKey = "releaseURL"
    private static let notifiedTagKey = "dev.sakuracord.release-check.notified-tag"

    static func schedule() async {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = .now.addingTimeInterval(6 * 60 * 60)
        try? await BGTaskScheduler.shared.submitTaskRequest(request)
    }

    static func notifyIfNewer() async {
        // Development and per-commit builds have no tag to compare, so they'd be told about every release.
        guard let installedTag = PadRelease.installedTag, let release = try? await PadRelease.newest() else { return }
        if release.tagName == installedTag {
            // Updated since the alert went out: take it out of Notification Center.
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["release-\(installedTag)"])
            return
        }
        guard release.tagName != UserDefaults.standard.string(forKey: notifiedTagKey) else { return }
        let content = UNMutableNotificationContent()
        let version = release.title
        if release.fixesSecurityVulnerability {
            content.title = "Security update available"
            content.body = "\(version) fixes a security vulnerability. Please update as soon as possible."
        } else {
            content.title = "SakuraCord update available"
            content.body = "\(version) is out. Tap to get it."
        }
        content.userInfo = [releaseURLKey: release.htmlUrl.absoluteString]
        let request = UNNotificationRequest(identifier: "release-\(release.tagName)", content: content, trigger: nil)
        guard (try? await UNUserNotificationCenter.current().add(request)) != nil else { return }
        UserDefaults.standard.set(release.tagName, forKey: notifiedTagKey)
    }
}

/// When this build's signature runs out and whose team signed it, read from the provisioning profile its signer embedded.
/// A build with no profile, such as one in the simulator, has no date.
enum PadSigning {
    private static let remindedKey = "dev.sakuracord.signing.reminded-expiration"
    /// A free Apple ID signs for seven days, so two days before the end is five days after signing.
    private static let lead: TimeInterval = 2 * 24 * 60 * 60

    private static let profile: [String: Any]? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              // The profile is a signed envelope around a plain property list.
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex),
              let profile = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound ..< end.upperBound], options: .init(), format: nil
              ) as? [String: Any]
        else { return nil }
        return profile
    }()

    static let expiration = profile?["ExpirationDate"] as? Date
    /// The team this build was signed for; its bundle ID carries it, so re-signing for another team installs a second copy.
    static let teamID = (profile?["TeamIdentifier"] as? [String])?.first

    /// True from five days after signing.
    static var isDue: Bool { expiration.map { $0.addingTimeInterval(-lead) <= .now } ?? false }

    /// Posts one reminder per signature, five days in or at once if that has passed.
    static func scheduleReminder() async {
        guard let expiration, expiration > .now,
              UserDefaults.standard.object(forKey: remindedKey) as? Date != expiration else { return }
        let content = UNMutableNotificationContent()
        content.title = "SakuraCord needs re-signing"
        content.body = "This build stops opening on \(expiration.formatted(date: .abbreviated, time: .shortened)). Re-sign it from Settings › Update and Sign."
        let delay = expiration.addingTimeInterval(-lead).timeIntervalSinceNow
        let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
        // The fixed identifier lets each activation replace the pending reminder rather than add another.
        let request = UNNotificationRequest(identifier: "signing-expiration", content: content, trigger: trigger)
        guard (try? await UNUserNotificationCenter.current().add(request)) != nil, trigger == nil else { return }
        UserDefaults.standard.set(expiration, forKey: remindedKey)
    }
}
