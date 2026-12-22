@testable import SakuraCordCore
import SwiftUI

/// What changed in the release this build came from, shown once per version to someone who is signed in.
@MainActor
enum PadWhatsNew {
    private static let seenKey = "dev.sakuracord.whats-new.seen"

    /// The release tag, or the app version for builds that were not made from a release.
    static var version: String {
        PadRelease.installedTag
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? ""
    }

    /// A new installation has nothing to catch up on, so it starts at this version without a tour.
    static func registerLaunch() {
        guard UserDefaults.standard.string(forKey: seenKey) == nil,
              !UserDefaultsSavedAccountStore.shared.hasSavedAccounts else { return }
        markSeen()
    }

    static var isDue: Bool { UserDefaults.standard.string(forKey: seenKey) != version }

    static func markSeen() { UserDefaults.standard.set(version, forKey: seenKey) }
}

/// Sized to its content: it is shown in the floating card the profile uses, which scrolls if it must.
struct PadWhatsNewView: View {
    @Binding var isPresented: Bool
    @State private var release: PadRelease?
    @State private var isLoading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text("What’s New").font(.title.bold())
                Text([release?.title ?? PadWhatsNew.version, release?.publishedAt?.formatted(date: .long, time: .omitted)]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityAddTraits(.isHeader)
            notes
            Button { isPresented = false } label: {
                Text("Continue").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(PadAccent.vivid)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            if let tag = PadRelease.installedTag { release = try? await PadRelease.tagged(tag) }
            isLoading = false
        }
    }

    @ViewBuilder private var notes: some View {
        if isLoading {
            ProgressView().frame(maxWidth: .infinity)
        } else if let release {
            PadChangelogView(release: release, simpleLimit: 10)
        } else {
            Text("SakuraCord has been updated. The release notes couldn’t be loaded; they’re in Settings › Update and Sign.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}
