import UIKit

/// Reply bubbles in the glass style are real Liquid Glass. The painter only reports where each one sits in its
/// row; live glass views beneath the timeline canvas show through its transparent background, under the text the
/// canvas draws, so the glass samples the wallpaper and the reply text stays crisp on top of it.
enum PadReplyGlass {
    struct Placement: Equatable {
        var frame: CGRect
    }

    // Rows are rasterised on the main thread; the painter that reports into this is not main-actor isolated.
    nonisolated(unsafe) private static var recording: [Placement] = []
    nonisolated(unsafe) private static var byRow: [AnyHashable: [Placement]] = [:]

    static func begin() { recording = [] }

    /// A frame in the row's own coordinates.
    static func record(_ frame: CGRect) {
        // Rows painted straight to the canvas report too, with no commit to clear them; the next rasterised row starts over.
        if recording.count < 64 { recording.append(Placement(frame: frame)) }
    }

    /// Keeps what the row just drew; a row that no longer has a glass reply forgets its old one.
    /// `originY` is where the row was drawn, for a row painted straight onto the canvas rather than into its own bitmap.
    static func commit(_ row: AnyHashable, originY: CGFloat = 0) {
        byRow[row] = recording.isEmpty ? nil : recording.map { Placement(frame: $0.frame.offsetBy(dx: 0, dy: -originY)) }
        recording = []
    }

    static func placements(forRow row: AnyHashable) -> [Placement] { byRow[row] ?? [] }

    /// One set of views per timeline, since a side chat has its own canvas.
    @MainActor private static let pools = NSMapTable<UIView, Pool>(keyOptions: .weakMemory, valueOptions: .strongMemory)

    @MainActor private final class Pool {
        /// Holds the views so a transcript glide can move them all with the canvas.
        let container = UIView()
        var views: [UIVisualEffectView] = []
        var shown: [Placement] = []
    }

    @MainActor private static func pool(for canvas: UIView) -> Pool {
        if let pool = pools.object(forKey: canvas) { return pool }
        let pool = Pool()
        pool.container.isUserInteractionEnabled = false
        pools.setObject(pool, forKey: canvas)
        return pool
    }

    /// The layer carrying every glass view of `canvas`.
    @MainActor static func layer(for canvas: UIView) -> CALayer { pool(for: canvas).container.layer }

    /// Shows one glass view per placement (in the canvas's coordinates), kept under `canvas` in its scroll view.
    @MainActor static func show(_ placements: [Placement], in scrollView: UIScrollView, below canvas: UIView) {
        let pool = pool(for: canvas)
        // The views scroll with the content, so an unchanged set needs no work; every glass view costs a live
        // backdrop render per frame, and touching them while scrolling is what made it stutter.
        guard placements != pool.shown else { return }
        pool.shown = placements
        if pool.container.superview !== scrollView { scrollView.insertSubview(pool.container, belowSubview: canvas) }
        while pool.views.count < placements.count {
            let view = makeView()
            pool.container.addSubview(view)
            pool.views.append(view)
        }
        // A reply keeps the view it already has, so rows entering or leaving do not hand every view a new frame.
        var spare: [UIVisualEffectView] = []
        var claimed = [Int: UIVisualEffectView]()
        for view in pool.views {
            if !view.isHidden,
               let index = placements.indices.first(where: { claimed[$0] == nil && placements[$0].frame == view.frame }) {
                claimed[index] = view
            } else {
                spare.append(view)
            }
        }
        for index in placements.indices where claimed[index] == nil { claimed[index] = spare.popLast() }
        for view in spare { view.isHidden = true }
        for (index, placement) in placements.enumerated() {
            guard let view = claimed[index] else { continue }
            view.isHidden = false
            if view.frame != placement.frame { view.frame = placement.frame }
        }
    }

    /// Swaps every glass view for a new one in the same place, as one left blurry does not recover (see PadGlassRefresh).
    @MainActor static func rebuild() {
        for case let pool as Pool in pools.objectEnumerator() ?? NSEnumerator() {
            pool.views = pool.views.map { old in
                let view = makeView()
                view.frame = old.frame
                view.isHidden = old.isHidden
                pool.container.insertSubview(view, aboveSubview: old)
                old.removeFromSuperview()
                return view
            }
        }
    }

    @MainActor private static func makeView() -> UIVisualEffectView {
        // The clear style blurs the wallpaper far less than the regular one, which smeared it into a dark band.
        // No layer shadow: it is drawn beneath translucent glass too, so it showed through as a dark fill.
        let effect = UIGlassEffect(style: .clear)
        effect.isInteractive = false
        // An explicit tint stops the system's Tinted Liquid Glass setting from darkening this bubble; it stays at the clearest level.
        effect.tintColor = .clear
        let view = UIVisualEffectView(effect: effect)
        view.cornerConfiguration = .capsule()
        view.isUserInteractionEnabled = false
        return view
    }
}
