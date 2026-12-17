import SwiftUI

/// A short, plain-language tour of an update, shown once per version to someone who is signed in.
/// Rewrite `highlights` for each release, in words anyone would use.
@MainActor
enum PadWhatsNew {
    struct Highlight: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { title }
    }

    static let highlights = [
        Highlight(
            symbol: "phone.bubble.fill",
            title: "Calls that feel alive",
            detail: "Your call on the Lock Screen and Dynamic Island now moves smoothly when someone speaks, joins, or you mute."
        ),
        Highlight(
            symbol: "bubble.left.and.bubble.right.fill",
            title: "Tidier chat bubbles",
            detail: "Short messages like “ok” or “hi” now keep a neat shape in the Classic and iOS 26 bubble styles."
        ),
        Highlight(
            symbol: "bolt.fill",
            title: "Quicker to come back to",
            detail: "Switching back to SakuraCord does less work, so it opens faster."
        ),
        Highlight(
            symbol: "checkmark.circle.fill",
            title: "“Mark as Read” goes away when it should",
            detail: "Once you reach the bottom of a chat, the banner clears itself."
        ),
        Highlight(
            symbol: "arrow.triangle.2.circlepath",
            title: "Easier updating",
            detail: "Update and Sign can now use your own signing certificate, and the pairing-file error is fixed."
        ),
    ]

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

struct PadWhatsNewView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What’s New")
                        .font(.largeTitle.bold())
                    if !PadWhatsNew.version.isEmpty {
                        Text(PadWhatsNew.version)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(PadWhatsNew.highlights) { highlight in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: highlight.symbol)
                                .font(.title2)
                                .foregroundStyle(PadAccent.vivid)
                                .frame(width: 34)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(highlight.title).font(.headline)
                                Text(highlight.detail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 40)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button { dismiss() } label: {
                Text("Continue").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(PadAccent.vivid)
            .padding(.horizontal, 28)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .presentationDragIndicator(.visible)
    }
}
