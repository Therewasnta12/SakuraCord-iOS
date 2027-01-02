@testable import SakuraCordCore
import ActivityKit
import SakuraCordLiveActivityKit
import SwiftUI

/// First-run personalization, shown after the terms and privacy policy. Each choice writes the same
/// preference Settings does, and only on Finish, so skipping changes nothing.
struct PadSetupView: View {
    let model: AppModel
    let onDone: () -> Void

    private enum Step: Int, CaseIterable {
        case interface, activities, composer, appearance, review

        var title: String {
            switch self {
            case .interface: "Interface"
            case .activities: "Live Activities"
            case .composer: "Message Composer"
            case .appearance: "Appearance"
            case .review: "Review"
            }
        }

        var heading: String {
            switch self {
            case .interface: "Choose your interface"
            case .activities: "Live Activities"
            case .composer: "Choose your input bar"
            case .appearance: "Light or dark?"
            case .review: "Ready to go"
            }
        }

        var detail: String {
            switch self {
            case .interface: "Tap a card to select it, or the magnifier to look closer."
            case .activities: "Optional. Shows your ongoing calls and upcoming server events on the Lock Screen and in the Dynamic Island."
            case .composer: "Where you write messages. You can change this later in Settings."
            case .appearance: "Follow your iPhone, or keep SakuraCord one way."
            case .review: "Tap any row to change it."
            }
        }
    }

    @State private var step = Step.interface
    @State private var isGoingBack = false
    @State private var layout = PadNavigationLayout.current
    @State private var activities = LiveActivitySettingsStore.shared.settings.liveActivitiesEnabled
    /// Nil for someone on the older Legacy bar, which setup does not offer and must not replace unasked.
    @State private var composer: PadComposerStyle?
    @State private var colorScheme: AppColorScheme
    @State private var zoomed: PadNavigationLayout?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        let appearance = model.appearanceSettings
        _composer = State(initialValue: appearance.composerBarAppearance == .defaultStyle ? .current : nil)
        _colorScheme = State(initialValue: appearance.colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Text(step.heading).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Text(step.detail).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    content
                }
                .frame(maxWidth: 480)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .id(step)
            .transition(reduceMotion ? .opacity : .push(from: isGoingBack ? .leading : .trailing))
            footer
        }
        .background { SakuraCordThemeBackground().ignoresSafeArea() }
        .tint(PadAccent.vivid)
        .sheet(item: $zoomed) { choice in
            screenshot(choice).padding().presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Skip Setup", action: onDone)
            }
            ProgressView(value: Double(step.rawValue + 1), total: Double(Step.allCases.count))
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
    }

    private var footer: some View {
        GlassEffectContainer {
            HStack {
                if step != .interface {
                    Button("Back") { go(to: Step(rawValue: step.rawValue - 1)) }
                        .buttonStyle(.glass)
                }
                Spacer()
                Button(step == .review ? "Finish Setup" : "Continue") {
                    if step == .review { finish() } else { go(to: Step(rawValue: step.rawValue + 1)) }
                }
                .buttonStyle(.glassProminent)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .interface: interfaceStep
        case .activities: activitiesStep
        case .composer: composerStep
        case .appearance: appearanceStep
        case .review: reviewStep
        }
    }

    private var interfaceStep: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(PadNavigationLayout.allCases) { choice in
                card(isSelected: layout == choice, action: { layout = choice }) {
                    screenshot(choice)
                    Text(choice.setupTitle).font(.headline)
                    Text(choice == .classic ? "The standard SakuraCord experience." : "An alternative navigation and application layout.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .overlay(alignment: .topLeading) {
                    Button("Inspect \(choice.setupTitle)", systemImage: "plus.magnifyingglass") { zoomed = choice }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .padding(6)
                }
            }
        }
    }

    @ViewBuilder private var activitiesStep: some View {
        // Drawn after the ongoing-call activity; the widget's own views live in its extension.
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("General").font(.headline)
                Spacer()
                Text("12:04").font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(.green)
            }
            HStack(spacing: 10) {
                ForEach(["mic.fill", "headphones", "video.fill", "phone.down.fill"], id: \.self) { symbol in
                    Image(systemName: symbol)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(symbol == "phone.down.fill" ? .red : .white.opacity(0.15), in: .capsule)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.black, in: .rect(cornerRadius: 26))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of a call's Live Activity")

        if !ActivityAuthorizationInfo().areActivitiesEnabled {
            Label("Live Activities are off for SakuraCord in iOS Settings.", systemImage: "exclamationmark.triangle")
                .font(.footnote)
        }
        ForEach([true, false], id: \.self) { enabled in
            card(isSelected: activities == enabled, action: { activities = enabled }) {
                Text(enabled ? "Enabled" : "Disabled").font(.headline)
                Text(enabled ? "Allow SakuraCord to show Live Activities and related real-time information."
                    : "Do not start or show SakuraCord Live Activities.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var composerStep: some View {
        ForEach(PadComposerStyle.allCases) { style in
            card(isSelected: composer == style, action: { composer = style }) {
                PadComposerPreview(style: style)
                Text(style.title).font(.headline)
                Text(style.detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var appearanceStep: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(AppColorScheme.allCases) { scheme in
                card(isSelected: colorScheme == scheme, action: { colorScheme = scheme }) {
                    if scheme == .system {
                        // Half light, half dark.
                        screenshot(layout, .light).overlay {
                            screenshot(layout, .dark).mask { Rectangle().scaleEffect(x: 0.5, anchor: .trailing) }
                        }
                    } else {
                        screenshot(layout, scheme == .dark ? .dark : .light)
                    }
                    Text(scheme.setupTitle).font(.subheadline.bold())
                }
            }
        }
        // The accent applies as it is tapped, as it does in Settings.
        PadAccentColorRow()
    }

    private var reviewStep: some View {
        VStack(spacing: 0) {
            summary(.interface, layout.setupTitle)
            summary(.activities, activities ? "Enabled" : "Disabled")
            summary(.composer, composer?.title ?? "Legacy")
            summary(.appearance, colorScheme.setupTitle)
        }
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
    }

    private func summary(_ target: Step, _ value: String) -> some View {
        Button { go(to: target) } label: {
            LabeledContent(target.title) {
                HStack {
                    Text(value)
                    Image(systemName: "chevron.right").imageScale(.small)
                }
            }
            .padding(16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func card(isSelected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                label()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(10)
            .background(.regularMaterial, in: .rect(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22).strokeBorder(.tint, lineWidth: isSelected ? 2 : 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func screenshot(_ choice: PadNavigationLayout, _ scheme: ColorScheme? = nil) -> some View {
        PadSetupScreenshot(name: choice == .classic ? "Setup Classic" : "Setup Tabs", scheme: scheme)
    }

    private func go(to target: Step?) {
        guard let target else { return }
        isGoingBack = target.rawValue < step.rawValue
        withAnimation(.smooth) { step = target }
    }

    private func finish() {
        UserDefaults.standard.set(layout.rawValue, forKey: PadNavigationLayout.storageKey)
        LiveActivitySettingsStore.shared.settings.liveActivitiesEnabled = activities
        var appearance = model.appearanceSettings
        appearance.colorScheme = colorScheme
        if let composer {
            appearance.composerBarAppearance = .defaultStyle
            UserDefaults.standard.set(composer.rawValue, forKey: PadComposerStyle.storageKey)
        }
        model.applyAppearanceSettings(appearance)
        onDone()
    }
}

/// A capture of the real interface, taken in offline testing mode; the catalog holds light and dark.
private struct PadSetupScreenshot: View {
    let name: String
    let scheme: ColorScheme?
    @Environment(\.colorScheme) private var current

    var body: some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .environment(\.colorScheme, scheme ?? current)
            .clipShape(.rect(cornerRadius: 14))
            .accessibilityHidden(true)
    }
}

/// The real composer chrome around still contents.
private struct PadComposerPreview: View {
    let style: PadComposerStyle

    var body: some View {
        let size: CGFloat = style == .compact ? 32 : 36
        ComposerChromeLayout(
            padStyle: style,
            appearance: .defaultStyle,
            focus: {},
            header: { EmptyView() },
            leading: { icon("plus", size) },
            input: {
                Text("Message")
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, minHeight: size, alignment: .leading)
            },
            accessories: { icon("face.smiling", size) },
            send: { icon("mic.fill", size) },
            overlay: { EmptyView() }
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func icon(_ name: String, _ size: CGFloat) -> some View {
        Image(systemName: name).frame(width: size, height: size)
    }
}

private extension PadNavigationLayout {
    static var current: Self { isTabs ? .tabs : .classic }
    var setupTitle: String { self == .classic ? "Default" : "Tabs V2" }
}

private extension AppColorScheme {
    var setupTitle: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
