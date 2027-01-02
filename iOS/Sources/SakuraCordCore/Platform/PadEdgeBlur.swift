import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Blurs what scrolls beneath an edge, with a radius that is strongest at the edge itself and falls to nothing inward.
struct PadEdgeBlur: View {
    /// The edge the blur sits on.
    let edge: VerticalEdge
    /// The fraction next to the edge that stays at full strength.
    var hold: CGFloat = 0

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                // The system turns a material solid here, which a bare blur filter would not.
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask(LinearGradient(
                        stops: [.init(color: .black, location: hold), .init(color: .clear, location: 1)],
                        startPoint: edge == .top ? .top : .bottom,
                        endPoint: edge == .top ? .bottom : .top
                    ))
            } else {
                PadVariableBlur(edge: edge, hold: hold)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PadVariableBlur: UIViewRepresentable {
    let edge: VerticalEdge
    let hold: CGFloat

    func makeUIView(context _: Context) -> PadVariableBlurView { PadVariableBlurView(edge: edge, hold: hold) }
    func updateUIView(_: PadVariableBlurView, context _: Context) {}
}

/// UIKit has no public variable blur, so this hands the effect view's backdrop Core Animation's private
/// `variableBlur` filter. Where a future iOS drops it, the edge is left clear.
private final class PadVariableBlurView: UIVisualEffectView {
    /// Building a CIContext is costly, and several edges blur on one screen.
    private static let context = CIContext()
    private let filter: NSObject?

    init(edge: VerticalEdge, hold: CGFloat) {
        filter = (NSClassFromString("CAFilter") as? NSObject.Type)?
            .perform(NSSelectorFromString("filterWithType:"), with: "variableBlur")?
            .takeUnretainedValue() as? NSObject
        super.init(effect: UIBlurEffect(style: .regular))
        isUserInteractionEnabled = false
        // The mask's alpha scales the radius. Core Image counts y from the bottom.
        let size: CGFloat = 100
        let gradient = CIFilter.smoothLinearGradient()
        gradient.color0 = .clear
        gradient.color1 = .black
        gradient.point0 = CGPoint(x: 0, y: edge == .top ? 0 : size)
        gradient.point1 = CGPoint(x: 0, y: edge == .top ? size * (1 - hold) : size * hold)
        let mask = gradient.outputImage.flatMap {
            Self.context.createCGImage($0, from: CGRect(x: 0, y: 0, width: size, height: size))
        }
        filter?.setValue(12, forKey: "inputRadius")
        filter?.setValue(mask, forKey: "inputMaskImage")
        filter?.setValue(true, forKey: "inputNormalizeEdges")
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PadVariableBlurView, _) in view.setNeedsLayout() }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    /// UIKit rebuilds the effect's layers on its own schedule, so the filter goes back on at every layout.
    override func layoutSubviews() {
        super.layoutSubviews()
        isHidden = filter == nil
        guard let filter else { return }
        subviews.first?.layer.filters = [filter]
        // The material samples what is behind it at a fraction of the screen's scale, which shows as blocks.
        subviews.first?.layer.setValue(traitCollection.displayScale, forKey: "scale")
        // The other layers are the material's grey tint.
        for tint in subviews.dropFirst() { tint.alpha = 0 }
    }
}
