import SwiftUI

/// Blurs what scrolls beneath an edge, strongest at the edge itself and fading to nothing inward.
struct PadEdgeBlur: View {
    /// The edge the blur sits on.
    let edge: VerticalEdge

    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask(LinearGradient(
                stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.5), location: 0.4), .init(color: .clear, location: 1)],
                startPoint: edge == .top ? .top : .bottom,
                endPoint: edge == .top ? .bottom : .top
            ))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
