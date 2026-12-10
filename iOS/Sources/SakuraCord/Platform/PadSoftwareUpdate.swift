import BackgroundTasks
import SwiftUI
import UserNotifications

struct PadRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadUrl: URL
    }

    let tagName: String
    let name: String?
    let htmlUrl: URL
    let body: String?
    let assets: [Asset]

    var ipa: URL? { assets.first { $0.name.hasSuffix(".ipa") }?.browserDownloadUrl }

    /// The notes as inline Markdown: the HTML markers are dropped, and the headings and bullets GitHub
    /// generates, which inline parsing would show as raw "##" and "*", become bold lines and dots.
    var displayNotes: AttributedString? {
        let lines = (body ?? "").split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> String? in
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
    // The list, not /releases/latest, because builds are often published as prereleases.
    private static let newestURL = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=1")!
    /// Stamped into the IPA by the release workflows; nil for local and per-commit builds.
    static let installedTag = Bundle.main.object(forInfoDictionaryKey: "SakuraCordReleaseTag") as? String

    static func newest() async throws -> PadRelease? {
        let (data, response) = try await URLSession.shared.data(from: newestURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([PadRelease].self, from: data).first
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
        let version = release.name ?? release.tagName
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

/// When this build's signature runs out, read from the provisioning profile its signer embedded.
/// A build with no profile, such as one in the simulator, has no date.
enum PadSigning {
    private static let remindedKey = "dev.sakuracord.signing.reminded-expiration"
    /// A free Apple ID signs for seven days, so two days before the end is five days after signing.
    private static let lead: TimeInterval = 2 * 24 * 60 * 60

    static let expiration: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              // The profile is a signed envelope around a plain property list.
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex),
              let profile = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound ..< end.upperBound], options: .init(), format: nil
              ) as? [String: Any]
        else { return nil }
        return profile["ExpirationDate"] as? Date
    }()

    /// True from five days after signing.
    static var isDue: Bool { expiration.map { $0.addingTimeInterval(-lead) <= .now } ?? false }

    /// Posts one reminder per signature, five days in or at once if that has passed.
    static func scheduleReminder() async {
        guard let expiration, expiration > .now,
              UserDefaults.standard.object(forKey: remindedKey) as? Date != expiration else { return }
        let content = UNMutableNotificationContent()
        content.title = "SakuraCord needs re-signing"
        content.body = "This build stops opening on \(expiration.formatted(date: .abbreviated, time: .shortened)). Re-sign it from Settings › Experimental."
        let delay = expiration.addingTimeInterval(-lead).timeIntervalSinceNow
        let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
        // The fixed identifier lets each activation replace the pending reminder rather than add another.
        let request = UNNotificationRequest(identifier: "signing-expiration", content: content, trigger: trigger)
        guard (try? await UNUserNotificationCenter.current().add(request)) != nil, trigger == nil else { return }
        UserDefaults.standard.set(expiration, forKey: remindedKey)
    }
}

/// Checks the newest GitHub release and hands its IPA to SideStore or AltStore to re-sign and install:
/// iOS won't let a sideloaded app replace its own signed bundle, so it can't patch itself.
struct PadSoftwareUpdateSection: View {
    private static let sideloaders = ["sidestore", "altstore"]
    private let installedTag = PadRelease.installedTag

    @Environment(\.openURL) private var openURL
    @State private var release: PadRelease?
    @State private var failure: String?
    @State private var isChecking = false

    var body: some View {
        Section {
            LabeledContent("Installed", value: installedTag ?? "Development build")
            if let expiration = PadSigning.expiration {
                LabeledContent("Signed Until", value: expiration.formatted(date: .abbreviated, time: .shortened))
            }
            if let release {
                LabeledContent("Latest", value: release.name ?? release.tagName)
                if release.tagName == installedTag {
                    Label("SakuraCord is up to date", systemImage: "checkmark.circle.fill")
                    // The same build installed again carries a fresh signature.
                    if PadSigning.expiration != nil, let ipa = release.ipa {
                        Button("Re-sign with SideStore or AltStore") { install(ipa, page: release.htmlUrl) }
                    }
                } else if let ipa = release.ipa {
                    HStack {
                        Button(installedTag == nil ? "Install Latest Release" : "Install Update") {
                            install(ipa, page: release.htmlUrl)
                        }
                        if release.fixesSecurityVulnerability { SecurityFixTag() }
                    }
                } else {
                    Link("Open Release on GitHub", destination: release.htmlUrl)
                }
                if let notes = release.displayNotes {
                    DisclosureGroup {
                        Text(notes)
                        .font(.interface(.callout))
                        .textSelection(.enabled)
                    } label: {
                        HStack {
                            Text("Release Notes")
                            if release.fixesSecurityVulnerability { SecurityFixTag() }
                        }
                    }
                }
            }
            // Shown with the last good result too, so a failed refresh isn't mistaken for "up to date".
            if let failure {
                Text(failure).foregroundStyle(.secondary)
            }
            Button(isChecking ? "Checking…" : "Check for Updates") { Task { await check() } }
                .disabled(isChecking)
        } header: {
            Text("Updates")
        } footer: {
            Text("Updates install through SideStore or AltStore, which re-sign the new build. Without either, the release opens on GitHub.")
        }
        .task { await check() }
    }

    private func check() async {
        isChecking = true
        defer { isChecking = false }
        do {
            release = try await PadRelease.newest()
            failure = release == nil ? "No releases have been published yet." : nil
        } catch {
            failure = "Couldn't check for updates: \(error.localizedDescription)"
        }
    }

    /// Tries each sideloader's install link in turn, then falls back to the release page.
    private func install(_ ipa: URL, page: URL, remaining: ArraySlice<String> = sideloaders[...]) {
        guard let scheme = remaining.first else { return openURL(page) }
        var link = URLComponents()
        link.scheme = scheme
        link.host = "install"
        link.queryItems = [URLQueryItem(name: "url", value: ipa.absoluteString)]
        openURL(link.url!) { accepted in
            if !accepted { install(ipa, page: page, remaining: remaining.dropFirst()) }
        }
    }
}
