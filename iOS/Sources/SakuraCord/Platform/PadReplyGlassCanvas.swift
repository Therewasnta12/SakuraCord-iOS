import UIKit

extension NativeTimelineCanvasView {
    private enum ReplyGlassSchedule {
        nonisolated(unsafe) static var pending: Set<ObjectIdentifier> = []
    }

    /// Called after each paint. Views are not touched mid-draw, so the update waits for the next main-queue turn.
    func scheduleReplyGlass() {
        let id = ObjectIdentifier(self)
        guard ReplyGlassSchedule.pending.insert(id).inserted else { return }
        Task { @MainActor [weak self] in
            ReplyGlassSchedule.pending.remove(id)
            self?.reconcileReplyGlass()
        }
    }

    /// Puts a glass view under each reply bubble on or near the screen. They sit in the scroll view's content space
    /// beneath the canvas, so they scroll with it and the reply text the canvas draws stays above them.
    func reconcileReplyGlass() {
        guard let scrollView = enclosingScrollView else { return }
        var wanted: [PadReplyGlass.Placement] = []
        let margin = visibleRect.height / 2
        if !items.isEmpty, var index = rowIndex(at: max(0, visibleRect.minY - margin)) {
            while items.indices.contains(index), displayedRowOrigin(at: index) < visibleRect.maxY + margin {
                let origin = displayedRowOrigin(at: index)
                for placement in PadReplyGlass.placements(forRow: items[index].identifier) {
                    wanted.append(.init(frame: placement.frame.offsetBy(dx: 0, dy: origin), shadow: placement.shadow))
                }
                index += 1
            }
        }
        PadReplyGlass.show(wanted, in: scrollView, below: self)
    }
}
