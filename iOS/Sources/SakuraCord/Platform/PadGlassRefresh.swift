@testable import SakuraCordCore
import SwiftUI
import UIKit

/// iOS 27 can leave Liquid Glass drawn blurry after a photo, camera, emoji, GIF or sticker picker closes,
/// until the app is reopened.
/// A momentary contrast change makes the window's glass resolve its look again.
struct PadGlassRefresh: ViewModifier {
    let isPickerOpen: Bool

    func body(content: Content) -> some View {
        content.onChange(of: isPickerOpen) { _, isOpen in
            if !isOpen { Task { await Self.refresh() } }
        }
    }

    private static func refresh() async {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        // The binding clears as the picker starts to close; glass refreshed beneath it could go stale again.
        while window.rootViewController?.presentedViewController != nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        window.traitOverrides.accessibilityContrast = window.traitCollection.accessibilityContrast == .high ? .normal : .high
        // Long enough to be drawn: a change undone within one frame never reaches the screen.
        try? await Task.sleep(for: .milliseconds(50))
        window.traitOverrides.remove(UITraitAccessibilityContrast.self)
    }
}
