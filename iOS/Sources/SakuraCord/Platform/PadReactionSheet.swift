import SwiftUI
import UIKit

/// A phone opens the timeline's reaction picker as a bottom sheet, like the composer's,
/// rather than as a screen-sized popover pointing at a row.
@MainActor
enum PadReactionSheet {
    private static weak var controller: UIViewController?

    static func present(_ content: some View, from view: UIView) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone, let host = view.window?.ak_topViewController else { return false }
        // The grabber sits in the sheet's top edge; the search field starts below it.
        let sheet = UIHostingController(rootView: content.padding(.top, 16))
        sheet.view.backgroundColor = .clear
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        host.present(sheet, animated: true)
        controller = sheet
        return true
    }

    static func dismiss() {
        controller?.dismiss(animated: true)
    }
}
