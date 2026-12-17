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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let colors = SakuraCordThemeStore.shared.activeTheme.colors(for: colorScheme)
        let accent = PadAccent.vivid
        ScrollView {
            VStack(spacing: 28) {
                header(accent: accent)
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(PadWhatsNew.highlights) { row($0, accent: accent) }
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 44)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button { dismiss() } label: {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(accent)
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .background {
            LinearGradient(
                colors: colors.map { $0.opacity(0.28) } + [Color.clear],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
        .presentationBackground(.background)
        .presentationDragIndicator(.visible)
    }

    private func header(accent: Color) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 76, height: 76)
                .glassEffect(.regular.tint(accent.opacity(0.18)), in: .circle)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("What’s New")
                    .font(.largeTitle.weight(.bold))
                if !PadWhatsNew.version.isEmpty {
                    Text("SakuraCord \(PadWhatsNew.version)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ highlight: PadWhatsNew.Highlight, accent: Color) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: highlight.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(accent)
                .frame(width: 44, height: 44)
                .background(accent.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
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
