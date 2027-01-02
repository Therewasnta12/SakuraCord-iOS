import SwiftUI

/// The accent choices macOS offers in System Settings; multicolour follows the theme.
enum PadAccentChoice: String, CaseIterable {
    case multicolor, blue, purple, pink, red, orange, yellow, green, graphite

    var uiColor: UIColor? {
        switch self {
        case .multicolor: nil
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .graphite: .systemGray
        }
    }

    var title: String { self == .multicolor ? "Multicolour" : rawValue.capitalized }
}

/// The accent tints controls only, so it is kept apart from the theme's gradient.
@MainActor @Observable final class PadAccentStore {
    static let shared = PadAccentStore()
    private static let key = "PadAccentChoice"

    var choice = UserDefaults.standard.string(forKey: key).flatMap(PadAccentChoice.init) ?? .multicolor {
        didSet {
            UserDefaults.standard.set(choice.rawValue, forKey: Self.key)
            AppAccentColorController.shared.apply()
            // The timeline, member list and other painted surfaces redraw on a theme commit; they cache the accent they last drew with.
            NotificationCenter.default.post(name: .sakuraCordThemeDidCommit, object: nil)
        }
    }
}

struct PadAccentColorRow: View {
    @Bindable private var store = PadAccentStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Accent Colour")
            HStack(spacing: 4) {
                ForEach(PadAccentChoice.allCases, id: \.self) { choice in
                    Button { store.choice = choice } label: {
                        swatch(choice).frame(width: 30, height: 44).contentShape(.rect)
                    }
                        .buttonStyle(.plain)
                        .accessibilityLabel(choice.title)
                        .accessibilityAddTraits(store.choice == choice ? .isSelected : [])
                }
            }
            Text(store.choice.title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padSettingsAnchor(.padAccentColor)
    }

    private func swatch(_ choice: PadAccentChoice) -> some View {
        Circle()
            .fill(choice.uiColor.map { AnyShapeStyle(Color($0)) }
                  ?? AnyShapeStyle(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .pink, .red], center: .center)))
            .frame(width: 24, height: 24)
            .overlay {
                if store.choice == choice { Circle().fill(.white).frame(width: 8, height: 8) }
            }
            .overlay { Circle().strokeBorder(.black.opacity(0.15)) }
    }
}
