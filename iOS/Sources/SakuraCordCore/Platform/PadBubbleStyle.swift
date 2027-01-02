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

    var cornerRadius: CGFloat {
        switch self {
        case .sakuraCord: 18
        case .classic: 15
        case .modern: 26
        }
    }

    /// The narrowest bubble: one line tall, which Messages draws round, but with a flat bottom long enough for the
    /// tail, which reaches 26.5 points in from the edge. A rounder bubble leaves part of the tail hanging free.
    func minimumBubbleWidth(lineHeight: CGFloat) -> CGFloat {
        guard self != .sakuraCord else { return lineHeight }
        let unit = InterfaceScale.metric(1)
        let height = lineHeight / unit
        return max(height + 12, min(cornerRadius, height / 2) + 26.5) * unit
    }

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
        .padSettingsAnchor(.padBubbleStyle)
    }
}
