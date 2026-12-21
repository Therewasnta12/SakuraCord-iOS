/// AppKit's scroll view maps closely onto UIScrollView: a clip view's bounds origin
/// *is* a UIScrollView's content offset, so the scroll view acts as its own clip view.
public typealias NSClipView = UIScrollView

public nonisolated enum NSBorderType: Sendable { case noBorder, lineBorder, bezelBorder, grooveBorder }
public nonisolated enum NSScrollerStyle: Sendable { case legacy, overlay }

open class NSScrollView: UIScrollView, UIScrollViewDelegate, @unchecked Sendable {
    public static let willStartLiveScrollNotification = Notification.Name("NSScrollViewWillStartLiveScroll")
    public static let didLiveScrollNotification = Notification.Name("NSScrollViewDidLiveScroll")
    public static let didEndLiveScrollNotification = Notification.Name("NSScrollViewDidEndLiveScroll")

    public enum Elasticity: Sendable { case automatic, none, allowed }

    /// Kept for the shared code that sets them; a phone's scroll views show no scroll bar.
    public var hasVerticalScroller = false
    public var hasHorizontalScroller = false
    public var autohidesScrollers = true
    private var isLiveScrolling = false
    public var drawsBackground = false
    public var borderType: NSBorderType = .noBorder
    public var scrollerStyle: NSScrollerStyle = .overlay
    public var usesPredominantAxisScrolling = true
    public var automaticallyAdjustsContentInsets = false
    public var scrollerInsets = UIEdgeInsets.zero
    /// macOS insets scroll views under the titlebar by itself.
    open var ak_insetsBelowToolbar: Bool { false }
    public var contentInsets: UIEdgeInsets {
        get { contentInset }
        set { contentInset = newValue }
    }

    public var verticalScrollElasticity: Elasticity = .automatic { didSet { alwaysBounceVertical = verticalScrollElasticity == .allowed } }
    public var horizontalScrollElasticity: Elasticity = .automatic { didSet { bounces = horizontalScrollElasticity != .none || verticalScrollElasticity != .none } }

    /// Whether a change in height alone keeps the content's place against the bottom edge, as a chat above a composer does.
    public var holdsBottomEdge = false
    private var isHoldingBottomEdge = false

    override open var frame: CGRect {
        get { super.frame }
        set {
            let oldSize = bounds.size, oldOffset = contentOffset.y, oldContentHeight = contentSize.height
            isHoldingBottomEdge = holdsBottomEdge
            super.frame = newValue.ak_validated(fallback: super.frame)
            isHoldingBottomEdge = false
            guard holdsBottomEdge else { return }
            guard oldSize.height > 0, bounds.width == oldSize.width, bounds.height != oldSize.height else {
                if contentOffset.y != oldOffset { scrollViewDidScroll(self) }
                return
            }
            settleOnBottomEdge(oldHeight: oldSize.height, oldOffset: oldOffset, oldContentHeight: oldContentHeight)
        }
    }

    /// The keyboard's animation covers only what changes while the frame is being set. An offset corrected in the
    /// layout pass that follows snaps to its end while the composer is still moving, so it is settled here.
    private func settleOnBottomEdge(oldHeight: CGFloat, oldOffset: CGFloat, oldContentHeight: CGFloat) {
        // UIScrollView clamps the offset of a view that grew, and that step is already animating.
        let clampedOffset = contentOffset.y
        // Observers lay out the document and its tiles, none of which may ride the animation.
        UIView.performWithoutAnimation {
            contentOffset.y = max(0, oldOffset + oldHeight - bounds.height)
            NotificationCenter.default.post(name: NSView.frameDidChangeNotification, object: self)
        }
        let offset = contentOffset.y
        // Content shorter than the view rests on its bottom edge, so it moves by the document's change in height too.
        let start = clampedOffset + contentSize.height - oldContentHeight
        guard start != offset else { return }
        isHoldingBottomEdge = true
        UIView.performWithoutAnimation { contentOffset.y = start }
        contentOffset.y = offset
        isHoldingBottomEdge = false
    }

    public var contentView: NSClipView { self }
    public var verticalScroller: UIView? { nil }
    public var horizontalScroller: UIView? { nil }

    public var documentView: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let documentView { addSubview(documentView) }
            syncContentSize()
        }
    }

    override public init(frame: CGRect) {
        super.init(frame: frame)
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        // The hard edge reads as a sudden block of blur under the toolbar.
        topEdgeEffect.style = .soft
        delegate = self
    }

    public required init?(coder: NSCoder) { super.init(coder: coder) }

    public func reflectScrolledClipView(_: NSClipView) { syncContentSize() }
    open func tile() {}
    public func flashScrollers() { flashScrollIndicators() }

    override open func layoutSubviews() {
        super.layoutSubviews()
        keyboardDismissMode = .interactive
        if ak_insetsBelowToolbar { insetBelowToolbar() }
        tile()
        syncContentSize()
    }

    private func insetBelowToolbar() {
        guard let window else { return }
        let frame = convert(bounds, to: nil)
        // The list runs to the screen's bottom edge, so its last row must scroll clear of the home indicator.
        let bottom = max(0, frame.maxY - (window.bounds.height - window.safeAreaInsets.bottom))
        if abs(contentInset.bottom - bottom) > 0.5 { contentInset.bottom = bottom }
        let top = max(0, max(UIWindow.ak_toolbarBottomY, window.ak_toolbarFloorY) - frame.minY)
        guard abs(contentInset.top - top) > 0.5 else { return }
        let restsAtTop = contentOffset.y <= -contentInset.top + 0.5
        contentInset.top = top
        if restsAtTop { contentOffset.y = -top }
    }

    func documentFrameDidChange(_ view: UIView) {
        if view === documentView { syncContentSize() }
    }

    public func syncContentSize() {
        var size = documentView?.frame.size ?? .zero
        // AppKit doesn't pan sideways without a horizontal scroller; UIKit would, whenever
        // the document is wider than the view, as a conversation's is while a column moves.
        let locksHorizontal = !hasHorizontalScroller && horizontalScrollElasticity != .allowed
        if locksHorizontal { size.width = min(size.width, bounds.width) }
        if contentSize != size { contentSize = size }
        if locksHorizontal, contentOffset.x != 0 { contentOffset.x = 0 }
    }

    open func scrollViewDidScroll(_: UIScrollView) {
        guard !isHoldingBottomEdge else { return }
        NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: self)
        if isTracking || isDecelerating {
            NotificationCenter.default.post(name: Self.didLiveScrollNotification, object: self)
        } else if isLiveScrolling {
            // Code that moves the offset cancels a fling without UIKit saying so, which would hold
            // the scroll work gate shut and stall every animated image (banners, frames, covers).
            endLiveScroll()
        }
    }

    open func scrollViewWillBeginDragging(_: UIScrollView) {
        isLiveScrolling = true
        NotificationCenter.default.post(name: Self.willStartLiveScrollNotification, object: self)
    }

    open func scrollViewDidEndDragging(_: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { endLiveScroll() }
    }

    open func scrollViewDidEndDecelerating(_: UIScrollView) {
        endLiveScroll()
    }

    open func scrollViewDidEndScrollingAnimation(_: UIScrollView) {
        endLiveScroll()
    }

    private func endLiveScroll() {
        guard isLiveScrolling else { return }
        isLiveScrolling = false
        NotificationCenter.default.post(name: Self.didEndLiveScrollNotification, object: self)
    }
}

public extension UIScrollView {
    /// NSScrollView.contentSize is the viewport; UIScrollView's is the document.
    var nsContentSize: CGSize { bounds.size }

    var documentVisibleRect: CGRect { bounds }

    func scroll(to point: CGPoint) { contentOffset = point }
    func constrainBoundsRect(_ rect: CGRect) -> CGRect { rect }
}
