import AppKitShim
import SwiftUI

/// One decoration layer's image and where it lands in the canvas.
struct ProfileFramePlacement {
    let image: CGImage
    let rect: CGRect
    let clip: CGRect?
}

/// Draws a decoration's placed images on the GPU when Metal acceleration is on for profile
/// decorations, and through a SwiftUI canvas otherwise.
struct ProfileFrameCanvas: View {
    let placements: (CGSize) -> [ProfileFramePlacement]

    var body: some View {
        if MetalFeature.profileDecorations.isEnabled {
            MetalPlacements(placements: placements)
        } else {
            Canvas { context, size in
                for placement in placements(size) {
                    var target = context
                    if let clip = placement.clip { target.clip(to: Path(clip)) }
                    target.draw(target.resolve(Image(decorative: placement.image, scale: 1)), in: placement.rect)
                }
            }
        }
    }
}

private struct MetalPlacements: UIViewRepresentable {
    let placements: (CGSize) -> [ProfileFramePlacement]

    func makeUIView(context _: Context) -> MetalFrameView { MetalFrameView() }

    func updateUIView(_ view: MetalFrameView, context _: Context) { view.display(placements) }
}
