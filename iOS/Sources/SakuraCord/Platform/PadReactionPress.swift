import AppKitShim
import UIKit

/// A finger on a reaction, as in Discord's app: a tap toggles it and a hold shows who reacted. macOS
/// toggles on the click itself, which on a phone reacted before a hold could be told from a tap.
@MainActor
final class PadReactionPress {
    private var pending: NativeTimelineCanvasView.ReactionPointerHit?
    private var hold: Task<Void, Never>?
    /// The hold has shown who reacted; the finger's lift must not click what lies under the reaction, such as an image it overlays.
    private var awaitsLift = false

    /// Takes a phone's press on a reaction; anything else acts at once, as a click does.
    func begin(_ hit: NativeTimelineCanvasView.ReactionPointerHit, in canvas: NativeTimelineCanvasView) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone, case .reaction = hit.target else { return false }
        pending = hit
        awaitsLift = false
        hold?.cancel()
        hold = Task { [weak self, weak canvas] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self, let canvas, let hit = pending else { return }
            pending = nil
            awaitsLift = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            _ = canvas.showMessageReactions(hit.message, selecting: hit.reaction?.id)
        }
        return true
    }

    /// The rest of a taken press: lifting before the hold toggles the reaction, and sliding off it lets it go.
    func follow(_ event: NSEvent, in canvas: NativeTimelineCanvasView) -> Bool {
        if awaitsLift {
            if event.type == .leftMouseUp { awaitsLift = false }
            return true
        }
        guard let hit = pending else { return false }
        let point = canvas.convert(event.locationInWindow, from: nil)
        if event.type == .leftMouseDragged, hit.frame.insetBy(dx: -12, dy: -12).contains(point) { return true }
        pending = nil
        hold?.cancel()
        if event.type == .leftMouseUp { canvas.activateReactionPointerHit(hit) }
        return true
    }
}
