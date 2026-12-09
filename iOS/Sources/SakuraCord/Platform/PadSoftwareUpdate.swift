import SwiftUI

/// Checks the newest GitHub release and hands its IPA to SideStore or AltStore to re-sign and install:
/// iOS won't let a sideloaded app replace its own signed bundle, so it can't patch itself.
struct PadSoftwareUpdateSection: View {
    private static let repository = "Therewasnta12/SakuraCord-iOS"
    private static let releasesPage = URL(string: "https://github.com/\(repository)/releases")!
    // The list, not /releases/latest, because builds are often published as prereleases.
    private static let newestRelease = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=1")!
    private static let sideloaders = ["sidestore", "altstore"]

    /// Stamped into the IPA by the release workflows; nil for local and per-commit builds.
    private let installedTag = Bundle.main.object(forInfoDictionaryKey: "SakuraCordReleaseTag") as? String

    @Environment(\.openURL) private var openURL
    @State private var release: Release?
    @State private var failure: String?
    @State private var isChecking = false

    struct Release: Decodable {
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
    }

    var body: some View {
        Section {
            LabeledContent("Installed", value: installedTag ?? "Development build")
            if let release {
                LabeledContent("Latest", value: release.name ?? release.tagName)
                if release.tagName == installedTag {
                    Label("SakuraCord is up to date", systemImage: "checkmark.circle.fill")
                } else if let ipa = release.ipa {
                    Button("Install Update") { install(ipa, page: release.htmlUrl) }
                } else {
                    Link("Open Release on GitHub", destination: release.htmlUrl)
                }
                if let notes = release.body, !notes.isEmpty {
                    DisclosureGroup("Release Notes") {
                        Text((try? AttributedString(
                            markdown: notes,
                            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                        )) ?? AttributedString(notes))
                        .font(.interface(.callout))
                        .textSelection(.enabled)
                    }
                }
            } else if let failure {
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
            let (data, response) = try await URLSession.shared.data(from: Self.newestRelease)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            release = try decoder.decode([Release].self, from: data).first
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
