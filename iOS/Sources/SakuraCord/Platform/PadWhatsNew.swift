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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var drifts = false

    var body: some View {
        let colors = SakuraCordThemeStore.shared.activeTheme.colors(for: colorScheme)
        let accent = PadAccent.vivid
        let brand = colors.count > 1 ? colors : [accent, accent.opacity(0.7)]
        ScrollView {
            VStack(spacing: 30) {
                header(accent: accent, brand: brand)
                GlassEffectContainer(spacing: 12) {
                    VStack(spacing: 12) {
                        ForEach(Array(PadWhatsNew.highlights.enumerated()), id: \.element.id) { index, highlight in
                            row(highlight, tone: brand[index % brand.count], brand: brand)
                                .reveal(shown, step: index + 1, reduceMotion: reduceMotion)
                                .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                    content
                                        .opacity(phase.isIdentity ? 1 : 0.4)
                                        .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                        .blur(radius: phase.isIdentity ? 0 : 3)
                                }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 48)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button { dismiss() } label: {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(accent)
            .padding(.horizontal, 28)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .reveal(shown, step: PadWhatsNew.highlights.count + 2, reduceMotion: reduceMotion)
        }
        .background { glow(brand) }
        .presentationBackground(.background)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: shown)
        .onAppear {
            shown = true
            drifts = true
        }
    }

    /// Soft pools of the theme's own colours behind the content.
    private func glow(_ brand: [Color]) -> some View {
        ZStack {
            Circle().fill(brand[0].opacity(colorScheme == .dark ? 0.34 : 0.30))
                .frame(width: 420).blur(radius: 90).offset(x: drifts && !reduceMotion ? -90 : -150, y: drifts && !reduceMotion ? -250 : -320)
            Circle().fill(brand[brand.count - 1].opacity(colorScheme == .dark ? 0.26 : 0.22))
                .frame(width: 380).blur(radius: 100).offset(x: drifts && !reduceMotion ? 110 : 170, y: drifts && !reduceMotion ? 260 : 200)
        }
        .animation(.easeInOut(duration: 9).repeatForever(autoreverses: true), value: drifts)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func header(accent: Color, brand: [Color]) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "sparkles")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(LinearGradient(colors: brand, startPoint: .topLeading, endPoint: .bottomTrailing))
                .symbolEffect(.bounce, options: .nonRepeating, value: shown)
                .symbolEffect(.breathe, isActive: !reduceMotion)
                .frame(width: 92, height: 92)
                .glassEffect(.regular.tint(accent.opacity(0.16)), in: .circle)
                .overlay {
                    Circle().strokeBorder(
                        AngularGradient(colors: brand + [brand[0]], center: .center),
                        lineWidth: 1.5
                    )
                    .opacity(0.55)
                }
                .accessibilityHidden(true)
                .reveal(shown, step: 0, reduceMotion: reduceMotion)
            VStack(spacing: 6) {
                Text("What’s New")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: brand, startPoint: .leading, endPoint: .trailing))
                if !PadWhatsNew.version.isEmpty {
                    Text("SakuraCord \(PadWhatsNew.version)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .reveal(shown, step: 1, reduceMotion: reduceMotion)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Each card is glass dyed with one of the theme's colours, taken in turn.
    private func row(_ highlight: PadWhatsNew.Highlight, tone: Color, brand: [Color]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return HStack(alignment: .center, spacing: 16) {
            Image(systemName: highlight.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(
                    LinearGradient(colors: [tone, tone.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 16, style: .continuous)
                )
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                .shadow(color: tone.opacity(0.4), radius: 8, y: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(highlight.title).font(.headline)
                Text(highlight.detail)
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.68))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [tone.opacity(0.22), tone.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
        .glassEffect(.regular.tint(tone.opacity(0.28)), in: shape)
        .overlay { shape.strokeBorder(LinearGradient(colors: [tone.opacity(0.55), .white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    /// Fades, un-blurs and floats in a beat after the item before it.
    func reveal(_ shown: Bool, step: Int, reduceMotion: Bool) -> some View {
        opacity(shown ? 1 : 0)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .scaleEffect(shown || reduceMotion ? 1 : 0.97)
            .offset(y: shown || reduceMotion ? 0 : 24)
            .animation(.smooth(duration: 0.85, extraBounce: 0.06).delay(reduceMotion ? 0 : 0.09 * Double(step)), value: shown)
    }
}
