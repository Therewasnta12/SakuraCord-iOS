@testable import SakuraCordCore
import SwiftUI
import UIKit

extension EnvironmentValues {
    /// True while the composer drops its Liquid Glass so that the system builds it anew.
    @Entry var isRebuildingGlass = false
}

/// iOS 27 can leave Liquid Glass drawn blurry after a picker closes, until the app is reopened.
/// The composer's and reply bubbles' glass is replaced rather than nudged with a trait change: a contrast
/// change passes through the frosted high-contrast look, which the glass can be left in.
struct PadGlassRefresh: ViewModifier {
    let isPickerOpen: Bool
    @State private var isRebuilding = false

    func body(content: Content) -> some View {
        content
            .environment(\.isRebuildingGlass, isRebuilding)
            .onChange(of: isPickerOpen) { _, isOpen in
                if !isOpen { Task { await rebuild() } }
            }
    }

    private func rebuild() async {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        // The binding clears as the picker starts to close; glass rebuilt beneath it could go stale again.
        while window.rootViewController?.presentedViewController != nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        PadReplyGlass.rebuild()
        setRebuilding(true)
        // Long enough to be drawn: a change undone within one frame never reaches the screen.
        try? await Task.sleep(for: .milliseconds(50))
        setRebuilding(false)
    }

    private func setRebuilding(_ value: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isRebuilding = value }
    }
}
