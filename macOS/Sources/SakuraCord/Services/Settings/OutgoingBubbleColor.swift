import AppKit
import SwiftUI

/// The fill of the user's own messages in bubble layouts.
nonisolated enum OutgoingBubbleColor: Hashable, Sendable {
    case blurple
    case iMessage
    case sms
    case theme
    /// A 0xRRGGBB sRGB colour.
    case custom(UInt32)

    static let blurpleHex: UInt32 = 0x5865F2

    init?(storageValue: String) {
        switch storageValue {
        case "blurple": self = .blurple
        case "imessage": self = .iMessage
        case "sms": self = .sms
        case "theme": self = .theme
        default:
            guard storageValue.hasPrefix("custom:"),
                  let hex = UInt32(storageValue.dropFirst(7), radix: 16), hex <= 0xFFFFFF
            else { return nil }
            self = .custom(hex)
        }
    }

    var storageValue: String {
        switch self {
        case .blurple: "blurple"
        case .iMessage: "imessage"
        case .sms: "sms"
        case .theme: "theme"
        case let .custom(hex): "custom:" + String(hex, radix: 16)
        }
    }
}

@MainActor
extension OutgoingBubbleColor {
    /// Read on every bubble draw, so it is cached rather than loaded from defaults each time.
    static var current = load()

    static func load() -> Self {
        guard case let .string(stored) = SettingsPreferenceStore.shared.value(for: .outgoingBubbleColor) else { return .blurple }
        return Self(storageValue: stored) ?? .blurple
    }

    static func apply(_ value: Self) {
        guard value != current else { return }
        current = value
        SettingsPreferenceStore.shared.set(.string(value.storageValue), for: .outgoingBubbleColor)
        // Timelines and typing bubbles already repaint on this.
        NotificationCenter.default.post(name: .sakuraCordThemeDidCommit, object: nil)
    }

    var nsColor: NSColor {
        switch self {
        case .blurple: Self.color(hex: Self.blurpleHex)
        case .iMessage: .systemBlue
        case .sms: .systemGreen
        case .theme: .sakuraCordAccentColor
        case let .custom(hex): Self.color(hex: hex)
        }
    }

    private static func color(hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
