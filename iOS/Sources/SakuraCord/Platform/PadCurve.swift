import SwiftUI

extension ConcentricRectangle {
    /// A corner that follows its container's, less the gap to the container's edge, and never
    /// tighter than `radius`; far from any edge it is simply `radius`.
    static func curve(_ radius: CGFloat, style: RoundedCornerStyle = .continuous) -> ConcentricRectangle {
        ConcentricRectangle(corners: .concentric(minimum: .fixed(radius)), isUniform: true)
    }
}

extension ConcentricRectangle {
    /// The inside-edge stroke `RoundedRectangle` offers, which this shape lacks.
    func strokeBorder<S: ShapeStyle>(_ style: S, lineWidth: CGFloat = 1) -> some View {
        stroke(style, lineWidth: lineWidth * 2).clipShape(self)
    }

    func strokeBorder<S: ShapeStyle>(_ style: S, style stroke: StrokeStyle) -> some View {
        var doubled = stroke
        doubled.lineWidth *= 2
        return self.stroke(style, style: doubled).clipShape(self)
    }
}
