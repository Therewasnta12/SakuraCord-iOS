import SwiftUI

/// The shape of message bubbles in bubble layouts: SakuraCord's own, the tail iMessage drew before iOS 26,
/// or iOS 26's rounder one that curls under the bubble.
@MainActor
enum PadBubbleStyle: String, CaseIterable, Identifiable {
    case sakuraCord, classic, modern

    private static let key = "dev.sakuracord.bubble-style"
    /// Read on every bubble draw, so it is cached rather than loaded from defaults each time.
    static var current = PadBubbleStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .sakuraCord

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .sakuraCord: "SakuraCord"
        case .classic: "Classic (before iOS 26)"
        case .modern: "iOS 26"
        }
    }

    var cornerRadius: CGFloat { self == .modern ? 26 : 18 }

    static func apply(_ style: Self) {
        guard style != current else { return }
        current = style
        UserDefaults.standard.set(style.rawValue, forKey: key)
        // Timelines and typing bubbles already repaint on this.
        NotificationCenter.default.post(name: .sakuraCordThemeDidCommit, object: nil)
    }
}

struct PadBubbleStylePicker: View {
    @State private var style = PadBubbleStyle.current

    var body: some View {
        Picker("Bubble style", selection: $style) {
            ForEach(PadBubbleStyle.allCases) { Text($0.title).tag($0) }
        }
        .onChange(of: style) { PadBubbleStyle.apply(style) }
    }
}
