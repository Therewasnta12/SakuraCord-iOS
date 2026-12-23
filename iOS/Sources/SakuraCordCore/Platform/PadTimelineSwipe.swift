import AppKitShim
import SakuraCordModels
import UIKit

/// Discord's message swipes: left replies, right edits your own message (iPad only). A finger, a
/// trackpad's two-finger slide, or a click and drag that doesn't start on text.
/// The canvas draws its rows itself; it shifts the swiped row by `offset(forRow:)`.
@MainActor
final class PadTimelineSwipe: NSObject, UIGestureRecognizerDelegate {
    private enum Action { case reply, edit }

    private static let threshold: CGFloat = 64
    private static let badgeSize: CGFloat = 36

    private weak var canvas: NativeTimelineCanvasView?
    private let badge = UIView()
    private let icon = UIImageView()
    private let haptics = UIImpactFeedbackGenerator(style: .light)
    private var active: (action: Action, message: Message)?
    private var slide: (row: Int, x: CGFloat)?
    private var passedThreshold = false
    private var isPointerDrag = false
    /// A snapshot of the outgoing attachment, slid off the one already drawn beneath it.
    private var card: (view: UIView, message: MessageID, from: Int, step: Int)?
    private var isReturningCard = false
    /// Set before UIKit cancels the canvas's touches, which the bridge would otherwise deliver as a click.
    private(set) var isSwiping = false

    func attach(to canvas: NativeTimelineCanvasView) {
        self.canvas = canvas
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue),
        ]
        pan.allowedScrollTypesMask = .continuous
        pan.delegate = self
        canvas.addGestureRecognizer(pan)
        badge.frame = CGRect(x: 0, y: 0, width: Self.badgeSize, height: Self.badgeSize)
        badge.layer.cornerRadius = Self.badgeSize / 2
        badge.isUserInteractionEnabled = false
        icon.frame = badge.bounds.insetBy(dx: 9, dy: 9)
        icon.contentMode = .scaleAspectFit
        icon.tintColor = .white
        badge.addSubview(icon)
    }

    /// The collapsed stack of attachments under a touch, whose swipes page through it.
    private func stack(at point: CGPoint) -> (message: Message, region: NativeTimelineRowLayout.AttachmentStackRegion)? {
        guard let canvas, let index = canvas.rowIndex(at: point.y), canvas.items.indices.contains(index),
              case let .message(row, _, _) = canvas.items[index],
              let region = canvas.layouts[index].attachmentStack, !region.isExpanded,
              region.frame.contains(CGPoint(x: point.x, y: point.y - canvas.displayedRowOrigin(at: index)))
        else { return nil }
        return (row.message, region)
    }

    func offset(forRow row: Int) -> CGFloat { slide?.row == row ? slide?.x ?? 0 : 0 }

    /// The stack under a sideways pan that has a page to go to in that direction.
    private func page(for gesture: UIPanGestureRecognizer)
        -> (message: Message, region: NativeTimelineRowLayout.AttachmentStackRegion, step: Int)? {
        guard let canvas, !isReturningCard,
              !canvas.overlayBlocksInteractions, !canvas.sendTransitionBlocksInteractions
        else { return nil }
        let velocity = gesture.velocity(in: canvas)
        guard abs(velocity.x) > abs(velocity.y), let hit = stack(at: gesture.location(in: canvas))
        else { return nil }
        let step = velocity.x < 0 ? 1 : -1
        return (0..<hit.region.count).contains(hit.region.index + step) ? (hit.message, hit.region, step) : nil
    }

    private func candidate(for gesture: UIPanGestureRecognizer) -> (action: Action, message: Message)? {
        guard let canvas, !canvas.overlayBlocksInteractions, !canvas.sendTransitionBlocksInteractions else { return nil }
        let velocity = gesture.velocity(in: canvas)
        // A scroll that drifts sideways must stay a scroll: a swipe shifts the row and holds the scroll back.
        guard abs(velocity.x) > abs(velocity.y) * 3 else { return nil }
        let point = gesture.location(in: canvas)
        guard stack(at: point) == nil else { return nil }
        guard let index = canvas.rowIndex(at: point.y),
              canvas.items.indices.contains(index),
              case let .message(row, _, _) = canvas.items[index],
              MessageOutboxPresentation.interactionMode(for: row.message).allowsMessageContextMenu,
              MessageReplyPresentationPolicy.allowsReplyAction(for: row.message)
        else { return nil }
        // Dragging across text selects it.
        if isPointerDrag, gesture.numberOfTouches > 0 {
            let local = CGPoint(x: point.x, y: point.y - canvas.displayedRowOrigin(at: index))
            guard canvas.textPointerHit(in: canvas.layouts[index], point: local) == nil else { return nil }
        }
        let message = row.message
        if velocity.x < 0 {
            return canvas.actions?.reply == nil ? nil : (.reply, message)
        }
        // A rightward drag goes back to the channel list, so it can't also edit.
        return nil
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        isPointerDrag = touch.type == .indirectPointer
        return true
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return false }
        isSwiping = page(for: pan) != nil || candidate(for: pan) != nil
        return isSwiping
    }

    /// A vertical drag fails this at once; only a sideways one holds the scroll view back.
    func gestureRecognizer(
        _: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        other is UIPanGestureRecognizer && other.view is UIScrollView
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard let canvas else { return }
        switch pan.state {
        case .began:
            if let page = page(for: pan) { return lift(page, at: pan.location(in: canvas)) }
            guard let candidate = candidate(for: pan) else { return finish() }
            active = candidate
            passedThreshold = false
            slide = canvas.rowIndex(at: pan.location(in: canvas).y).map { ($0, 0) }
            icon.image = UIImage(systemName: candidate.action == .reply ? "arrowshape.turn.up.left.fill" : "pencil")
            badge.backgroundColor = NSColor.sakuraCordAccentColor
            badge.center.y = pan.location(in: canvas).y
            canvas.addSubview(badge)
            haptics.prepare()
            follow(pan)
        case .changed:
            if card == nil { follow(pan) } else { drag(pan) }
        case .ended:
            if let active, passedThreshold { perform(active) }
            settle(pan)
            finish()
        default:
            settle(nil)
            finish()
        }
    }

    private func lift(
        _ page: (message: Message, region: NativeTimelineRowLayout.AttachmentStackRegion, step: Int), at point: CGPoint
    ) {
        guard let canvas, let row = canvas.rowIndex(at: point.y) else { return finish() }
        card?.view.removeFromSuperview()
        let frame = page.region.frame.offsetBy(dx: 0, dy: canvas.displayedRowOrigin(at: row))
        guard let view = canvas.resizableSnapshotView(from: frame, afterScreenUpdates: false, withCapInsets: .zero)
        else { return finish() }
        view.frame = frame
        view.isUserInteractionEnabled = false
        canvas.addSubview(view)
        card = (view, page.message.id, page.region.index, page.step)
        setPagingAttachments(true)
        canvas.model?.updateAttachmentStack(page.message.id) { $0.top = page.region.index + page.step }
    }

    private func drag(_ pan: UIPanGestureRecognizer) {
        guard let canvas, let card else { return }
        let moved = pan.translation(in: canvas).x
        card.view.transform = CGAffineTransform(translationX: card.step > 0 ? min(0, moved) : max(0, moved), y: 0)
    }

    /// A far or fast enough drag sends the card away; anything else, or a cancel, brings it back.
    private func settle(_ pan: UIPanGestureRecognizer?) {
        guard let canvas, let card else { return }
        let view = card.view
        let toward = CGFloat(-card.step)
        let turned = pan.map {
            $0.translation(in: canvas).x * toward > view.bounds.width / 4 || $0.velocity(in: canvas).x * toward > 400
        } ?? false
        if turned {
            self.card = nil
            let distance = UIAccessibility.isReduceMotionEnabled ? 0 : toward * view.bounds.width
            UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut) {
                view.transform = CGAffineTransform(translationX: distance, y: 0)
                view.alpha = 0
            } completion: { _ in view.removeFromSuperview() }
            return
        }
        isReturningCard = true
        UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut) {
            view.transform = .identity
        } completion: { [weak self] _ in
            canvas.model?.updateAttachmentStack(card.message) { $0.top = card.from }
            self?.card = nil
            self?.isReturningCard = false
            // Outlasts the redraw of the restored attachment, so the other one never flashes.
            UIView.animate(withDuration: 0.1, delay: 0.05) { view.alpha = 0 } completion: { _ in view.removeFromSuperview() }
        }
    }

    private func follow(_ pan: UIPanGestureRecognizer) {
        guard let canvas, let active else { return }
        let moved = pan.translation(in: canvas).x
        let distance = min(max(0, active.action == .reply ? -moved : moved), Self.threshold)
        let progress = distance / Self.threshold
        let travel = progress * (Self.badgeSize + 16)
        badge.center.x = active.action == .reply
            ? canvas.bounds.maxX + Self.badgeSize / 2 - travel
            : canvas.bounds.minX - Self.badgeSize / 2 + travel
        badge.alpha = progress
        if let row = slide?.row {
            // Past the threshold the row resists, as a rubber band does.
            let raw = active.action == .reply ? min(0, moved) : max(0, moved)
            let excess = abs(raw) - Self.threshold
            let x = excess > 0 ? (Self.threshold + excess * 0.3) * (raw < 0 ? -1 : 1) : raw
            slide = (row, x)
            redraw(row: row)
        }
        badge.transform = CGAffineTransform(scaleX: 0.7 + 0.3 * progress, y: 0.7 + 0.3 * progress)
        let passed = progress >= 1
        if passed, !passedThreshold { haptics.impactOccurred() }
        passedThreshold = passed
    }

    private func perform(_ active: (action: Action, message: Message)) {
        guard let canvas else { return }
        switch active.action {
        case .reply: canvas.actions?.reply?(active.message)
        case .edit: _ = canvas.beginEditingCurrentUserMessage(active.message.id)
        }
    }

    private func redraw(row: Int) {
        guard let canvas, canvas.items.indices.contains(row) else { return }
        canvas.setNeedsDisplay(canvas.rowFrame(at: row).insetBy(dx: -canvas.bounds.width, dy: 0))
        // Animated avatars and decorations are views above the canvas, so they follow the row by hand.
        let shift = CGAffineTransform(translationX: offset(forRow: row), y: 0)
        for (key, overlay) in canvas.animatedMediaOverlays where key.row == canvas.items[row].identifier {
            overlay.transform = shift
        }
    }

    private func setPagingAttachments(_ isPaging: Bool) {
        guard let model = canvas?.model else { return }
        PadLayout.forModel(model).isPagingAttachments = isPaging
    }

    private func finish() {
        isSwiping = false
        setPagingAttachments(false)
        if let row = slide?.row {
            slide = nil
            redraw(row: row)
        }
        active = nil
        passedThreshold = false
        badge.removeFromSuperview()
        badge.transform = .identity
    }
}
