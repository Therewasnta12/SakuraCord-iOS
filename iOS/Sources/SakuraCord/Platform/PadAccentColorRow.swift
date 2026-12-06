import SwiftUI
import UIKit

/// The app's accent is the theme's first colour, so this edits that colour directly.
struct PadAccentColorRow: View {
    private let themeStore = SakuraCordThemeStore.shared

    private var accent: Binding<Color> {
        Binding {
            let color = themeStore.activeTheme.activeColors.first ?? SakuraCordGradientTheme.defaultTheme.colors[0]
            return Color(hue: color.hue, saturation: color.saturation, brightness: 0.82)
        } set: { newValue in
            var hue: CGFloat = 0, saturation: CGFloat = 0
            guard UIColor(newValue).getHue(&hue, saturation: &saturation, brightness: nil, alpha: nil) else { return }
            var theme = themeStore.activeTheme
            theme.setColor(SakuraCordThemeColor(hue: hue, saturation: saturation), at: 0)
            themeStore.apply(theme)
        }
    }

    var body: some View {
        ColorPicker("Accent Colour", selection: accent, supportsOpacity: false)
    }
}
