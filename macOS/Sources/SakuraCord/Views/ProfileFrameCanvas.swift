import SwiftUI

/// One decoration layer's image and where it lands in the canvas.
struct ProfileFramePlacement {
    let image: CGImage
    let rect: CGRect
    let clip: CGRect?
}

/// Draws a decoration's placed images. The phone replaces this file with a Metal renderer.
struct ProfileFrameCanvas: View {
    let placements: (CGSize) -> [ProfileFramePlacement]

    var body: some View {
        Canvas { context, size in
            for placement in placements(size) {
                var target = context
                if let clip = placement.clip { target.clip(to: Path(clip)) }
                target.draw(target.resolve(Image(decorative: placement.image, scale: 1)), in: placement.rect)
            }
        }
    }
}
