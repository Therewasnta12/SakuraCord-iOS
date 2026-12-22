import SwiftUI
import UIKit

/// A phone opens the timeline's reaction picker as a bottom sheet, like the composer's,
/// rather than as a screen-sized popover pointing at a row.
@MainActor
enum PadReactionSheet {
    private static weak var controller: UIViewController?

    static func present(_ content: some View, from view: UIView) -> Bool {
        guard let host = view.window?.ak_topViewController else { return false }
        // The grabber sits in the sheet's top edge; the search field starts below it.
        let sheet = UIHostingController(rootView: content.padding(.top, 16))
        sheet.view.backgroundColor = .clear
        let detents: [UISheetPresentationController.Detent] = [.medium(), .large()]
        // The system's own background turns opaque once the sheet is pulled up to full height.
        for detent in detents { detent.backgroundEffect = UIGlassEffect() }
        sheet.sheetPresentationController?.detents = detents
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        host.present(sheet, animated: true)
        controller = sheet
        return true
    }

    static func dismiss() {
        controller?.dismiss(animated: true)
    }
}

extension View {
    /// Keeps a sheet's background Liquid Glass at every height; the system's own turns opaque at full height.
    func padGlassSheet() -> some View {
        presentationBackground { Color.clear.glassEffect(.regular, in: .rect) }
    }
}
