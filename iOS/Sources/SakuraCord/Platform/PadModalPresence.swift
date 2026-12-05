import AppKitShim
import Observation
import UIKit

/// Whether any window modal is up. The navigation bar floats above them, so the chrome steps aside.
@MainActor @Observable
final class PadModalPresence {
    static let shared = PadModalPresence()
    private var presented: Set<ObjectIdentifier> = []
    var isActive: Bool { !presented.isEmpty }

    func set(_ isPresented: Bool, for owner: ObjectIdentifier) {
        if isPresented { presented.insert(owner) } else { presented.remove(owner) }
    }

    // A phone's popovers are as wide as the screen, so the floating bar would sit over them too.
    private init() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        for (name, isPresented) in [(NSPopover.willShowNotification, true), (NSPopover.didCloseNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let popover = note.object as? NSPopover else { return }
                MainActor.assumeIsolated { PadModalPresence.shared.set(isPresented, for: ObjectIdentifier(popover)) }
            }
        }
        // A context menu opens at full card width too, and the bar would be drawn across its first rows.
        for (name, isPresented) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let menu = note.object as? NSMenu else { return }
                MainActor.assumeIsolated { PadModalPresence.shared.set(isPresented, for: ObjectIdentifier(menu)) }
            }
        }
    }
}
