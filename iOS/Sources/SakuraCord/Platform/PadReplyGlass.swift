import UIKit

/// Reply bubbles in the glass style are real Liquid Glass. The painter only reports where each one sits in its
/// row; live glass views beneath the timeline canvas show through its transparent background, under the text the
/// canvas draws, so the glass samples the wallpaper and the reply text stays crisp on top of it.
enum PadReplyGlass {
    struct Placement: Equatable {
        var frame: CGRect
        var shadow: Bool
    }

    // Rows are rasterised on the main thread; the painter that reports into this is not main-actor isolated.
    nonisolated(unsafe) private static var recording: [Placement] = []
    nonisolated(unsafe) private static var byRow: [AnyHashable: [Placement]] = [:]

    static func begin() { recording = [] }

    /// A frame in the row's own coordinates.
    static func record(_ frame: CGRect, shadow: Bool) {
        // Rows painted straight to the canvas report too, with no commit to clear them; the next rasterised row starts over.
        if recording.count < 64 { recording.append(Placement(frame: frame, shadow: shadow)) }
    }

    /// Keeps what the row just drew; a row that no longer has a glass reply forgets its old one.
    static func commit(_ row: AnyHashable) {
        byRow[row] = recording.isEmpty ? nil : recording
        recording = []
    }

    static func placements(forRow row: AnyHashable) -> [Placement] { byRow[row] ?? [] }

    /// One set of views per timeline, since a side chat has its own canvas.
    @MainActor private static let pools = NSMapTable<UIView, Pool>(keyOptions: .weakMemory, valueOptions: .strongMemory)

    @MainActor private final class Pool {
        var views: [UIVisualEffectView] = []
    }

    /// Shows one glass view per placement (in the canvas's coordinates), kept under `canvas` in its scroll view.
    @MainActor static func show(_ placements: [Placement], in scrollView: UIScrollView, below canvas: UIView) {
        let pool = pools.object(forKey: canvas) ?? Pool()
        pools.setObject(pool, forKey: canvas)
        while pool.views.count < placements.count { pool.views.append(makeView()) }
        for (index, view) in pool.views.enumerated() {
            guard index < placements.count else {
                view.isHidden = true
                continue
            }
            let placement = placements[index]
            if view.superview !== scrollView { scrollView.insertSubview(view, belowSubview: canvas) }
            view.isHidden = false
            if view.frame != placement.frame { view.frame = placement.frame }
            view.layer.shadowOpacity = placement.shadow ? 0.4 : 0
        }
    }

    @MainActor private static func makeView() -> UIVisualEffectView {
        let effect = UIGlassEffect()
        effect.isInteractive = false
        // Plain glass over a busy wallpaper is as light as the reply's grey text; the tint gives it the contrast the
        // painted bubble's window-colour fill had.
        effect.tintColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.5) : UIColor.white.withAlphaComponent(0.45) }
        let view = UIVisualEffectView(effect: effect)
        view.cornerConfiguration = .capsule()
        view.isUserInteractionEnabled = false
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowRadius = 10
        view.layer.shadowOffset = .zero
        return view
    }
}
