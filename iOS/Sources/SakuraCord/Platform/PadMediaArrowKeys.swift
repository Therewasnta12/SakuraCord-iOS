import AppKitShim
import SwiftUI

/// The media viewer's touch and keyboard input. iOS spends the arrow keys on moving focus between
/// controls before SwiftUI's `onKeyPress` can see them, so the viewer takes them first; the image's
/// swipes and taps (`PadMediaZoomGestures`) reach the viewer through the environment.
struct PadMediaArrowKeys: ViewModifier {
    let move: (Int) -> Void
    @State private var monitor: Any?
    @State private var chromeHidden = false

    func body(content: Content) -> some View {
        content
            .environment(\.padMediaMove, move)
            .environment(\.padMediaChromeHidden, chromeHidden)
            .environment(\.padToggleMediaChrome) { withAnimation(.easeOut(duration: 0.2)) { chromeHidden.toggle() } }
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.keyCode == 123 || event.keyCode == 124,
                          event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
                          !NSMenu.ak_isOpen,
                          !(event.window?.firstResponder is UITextField),
                          !(event.window?.firstResponder is UITextView)
                    else { return event }
                    move(event.keyCode == 123 ? -1 : 1)
                    return nil
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}
