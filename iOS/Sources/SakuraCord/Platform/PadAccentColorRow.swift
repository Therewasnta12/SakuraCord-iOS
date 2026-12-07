import SwiftUI

/// The accent tints controls only, so it is kept apart from the theme's gradient, which it follows until first picked.
@MainActor @Observable final class PadAccentStore {
    static let shared = PadAccentStore()
    private static let key = "PadAccentColor"

    var color = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(SakuraCordThemeColor.self, from: $0) } {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(color), forKey: Self.key)
            AppAccentColorController.shared.apply()
        }
    }

    var resolved: SakuraCordThemeColor {
        color ?? SakuraCordThemeStore.shared.committedTheme.activeColors.first ?? SakuraCordGradientTheme.defaultTheme.colors[0]
    }
}

/// Angle is hue, distance from the centre is saturation.
struct PadAccentColorRow: View {
    private let accentStore = PadAccentStore.shared
    private let diameter: CGFloat = 220

    var body: some View {
        let color = accentStore.resolved
        let radius = diameter / 2
        let angle = Angle.degrees(color.hue * 360 - 90).radians
        VStack(spacing: 12) {
            Text("Accent Colour")
                .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                Circle().fill(AngularGradient(colors: (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 0.9) },
                                              center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
                Circle()
                    .fill(Color(hue: color.hue, saturation: color.saturation, brightness: 0.9))
                    .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
                    .shadow(radius: 2)
                    .frame(width: 28, height: 28)
                    .offset(x: cos(angle) * color.saturation * radius, y: sin(angle) * color.saturation * radius)
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let x = drag.location.x - radius, y = drag.location.y - radius
                let hue = (atan2(y, x) + .pi / 2) / (2 * .pi)
                accentStore.color = SakuraCordThemeColor(hue: hue < 0 ? hue + 1 : hue, saturation: min(1, hypot(x, y) / radius))
            })
            .accessibilityLabel("Accent colour wheel")
        }
        .frame(maxWidth: .infinity)
    }
}
