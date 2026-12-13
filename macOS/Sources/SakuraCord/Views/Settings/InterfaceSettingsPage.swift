import SakuraCordModels
import SwiftUI

struct InterfaceSettingsPage: View {
    let model: AppModel
    let state: SettingsViewState

    @State private var value = InterfaceSettingsSnapshot.defaults
    @State private var appearanceValue = AppearanceSettingsSnapshot.defaults
    var body: some View {
        SettingsPageForm(page: .interface, state: state) {
            InterfaceSizeSection(value: $appearanceValue.interfaceSize, state: state)
            InterfaceMessagesSection(
                value: $appearanceValue,
                reset: resetMessageAppearance,
                state: state
            )
            InputBarSettingsSection(value: $appearanceValue, state: state)
            InterfaceReplySection(value: $value, state: state)
            InterfaceTimeSection(value: $value, state: state)
            ChatWallpaperSettingsSection(model: model, state: state)
        }
        .task {
            value = model.interfaceSettings
            appearanceValue = model.appearanceSettings
        }
        .onChange(of: value) { _, newValue in
            model.applyInterfaceSettings(newValue)
        }
        .onChange(of: appearanceValue) { _, newValue in
            model.applyAppearanceSettings(newValue)
        }
        // Keyboard shortcuts can change the size while this page is open.
        .onChange(of: model.appearanceSettings.interfaceSize) { _, newValue in
            appearanceValue.interfaceSize = newValue
        }
    }

    private func resetMessageAppearance() {
        appearanceValue.serverMessageAppearance = .defaultStyle
        appearanceValue.directMessageAppearance = .defaultStyle
        appearanceValue.groupMessageAppearance = .defaultStyle
        appearanceValue.messageSpacing =
            AppearanceSettingsSnapshot.defaultMessageSpacing
    }
}

private struct InterfaceSizeSection: View {
    @Binding var value: Double
    let state: SettingsViewState

    // The settings window follows the interface size too, so dragging
    // previews the value and applies it on release; keyboard and
    // accessibility adjustments apply immediately.
    @State private var draft = InterfaceScale.defaultFactor
    @State private var isEditing = false

    // Whole percentages keep the native slider's step count exact; the
    // fractional range 0.8...1.4 can otherwise lose its final 0.1 step.
    private var percentage: Binding<Double> {
        Binding(
            get: { (draft * 100).rounded() },
            set: { draft = $0 / 100 }
        )
    }

    private var percentageRange: ClosedRange<Double> {
        (InterfaceScale.range.lowerBound * 100).rounded()
            ... (InterfaceScale.range.upperBound * 100).rounded()
    }

    var body: some View {
        Section {
            LabeledContent("Interface size") {
                HStack(spacing: InterfaceScale.metric(10)) {
                    Slider(
                        value: percentage,
                        in: percentageRange,
                        step: (InterfaceScale.step * 100).rounded(),
                        neutralValue: InterfaceScale.defaultFactor * 100
                    ) {
                        Text("Interface size", bundle: #bundle)
                    } minimumValueLabel: {
                        Image(systemName: "textformat.size.smaller")
                            .font(.interface(.caption))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("Smaller", bundle: #bundle))
                    } maximumValueLabel: {
                        Image(systemName: "textformat.size.larger")
                            .font(.interface(.title3))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("Larger", bundle: #bundle))
                    } tick: { stop in
                        stop == InterfaceScale.defaultFactor * 100
                            ? SliderTick(stop) { Text("Default", bundle: #bundle) }
                            : SliderTick(stop)
                    } onEditingChanged: { editing in
                        isEditing = editing
                        if !editing { value = draft }
                    }
                    .labelsHidden()
                    .tint(SakuraCordAccentColor.color)
                    .frame(minWidth: InterfaceScale.metric(220))
                    Text(draft, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .frame(minWidth: InterfaceScale.metric(42), alignment: .trailing)
                }
            }
            .accessibilityValue(
                Text(draft, format: .percent.precision(.fractionLength(0)))
            )
            .settingsControlAnchor(.interfaceSize, state: state)
        } header: {
            Text("Interface", bundle: #bundle)
        }
        .onAppear { draft = value }
        .onChange(of: value) { _, newValue in
            if !isEditing { draft = newValue }
        }
        .onChange(of: draft) { _, newValue in
            if !isEditing { value = newValue }
        }
    }
}

private struct InterfaceMessagesSection: View {
    @Binding var value: AppearanceSettingsSnapshot
    let reset: () -> Void
    let state: SettingsViewState
    @AppStorage(InterfaceTypographyMetrics.messageTextSizeKey) private var messageTextSize = InterfaceTypographyMetrics.defaultMessageTextSize

    private var isUsingDefaults: Bool {
        messageTextSize == InterfaceTypographyMetrics.defaultMessageTextSize
            && value.serverMessageAppearance == .defaultStyle
            && value.directMessageAppearance == .defaultStyle
            && value.groupMessageAppearance == .defaultStyle
            && value.messageSpacing
                == AppearanceSettingsSnapshot.defaults.messageSpacing
    }

    var body: some View {
        Section {
            appearancePicker(
                LocalizedStringResource("Direct messages", bundle: #bundle),
                selection: $value.directMessageAppearance,
                showsIncomingIdentity: false
            )
                .settingsControlAnchor(.directMessageAppearance, state: state)
            appearancePicker(LocalizedStringResource("Group chats", bundle: #bundle), selection: $value.groupMessageAppearance)
                .settingsControlAnchor(.groupMessageAppearance, state: state)
            appearancePicker(LocalizedStringResource("Server channels", bundle: #bundle), selection: $value.serverMessageAppearance)
                .settingsControlAnchor(.messageAppearance, state: state)

            OutgoingBubbleColorPicker()
                .settingsControlAnchor(.outgoingBubbleColor, state: state)

            LabeledContent("Density") {
                HStack {
                    Slider(
                        value: $value.messageSpacing,
                        in: AppearanceSettingsSnapshot.messageSpacingRange,
                        step: 1
                    )
                    .tint(SakuraCordAccentColor.color)
                    .frame(minWidth: InterfaceScale.metric(220))
                    Text("\(Int(value.messageSpacing)) pt")
                        .monospacedDigit()
                        .frame(width: InterfaceScale.metric(42), alignment: .trailing)
                }
            }
            .accessibilityValue(
                "\(Int(value.messageSpacing)) points between messages"
            )
            .settingsControlAnchor(.messageDensity, state: state)

            Stepper(value: $messageTextSize, in: InterfaceTypographyMetrics.messageTextSizeRange, step: 1) {
                LabeledContent("Font size", value: "\(Int(messageTextSize)) pt")
            }

            Button("Reset to Defaults") { messageTextSize = InterfaceTypographyMetrics.defaultMessageTextSize; reset() }
                .disabled(isUsingDefaults)
                .settingsControlAnchor(.resetMessageAppearance, state: state)
        } header: {
            Text("Messages", bundle: #bundle)
        }
    }

    private func appearancePicker(
        _ title: LocalizedStringResource,
        selection: Binding<MessageAppearance>,
        showsIncomingIdentity: Bool = true
    ) -> some View {
        LabeledContent {
            MessageAppearancePicker(selection: selection, showsIncomingIdentity: showsIncomingIdentity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(title))
        } label: {
            Text(title)
        }
    }
}

private struct InterfaceReplySection: View {
    @Binding var value: InterfaceSettingsSnapshot
    let state: SettingsViewState

    var body: some View {
        Section {
            Picker("Reply style", selection: $value.replyStyle) {
                ForEach(InterfaceReplyStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .settingsControlAnchor(.replyStyle, state: state)
            Toggle("Reply shadow", isOn: $value.replyShadow)
                .disabled(value.replyStyle != .glass)
                .settingsControlAnchor(.replyShadow, state: state)
        } header: {
            Text("Replies", bundle: #bundle)
        } footer: {
            Text("Keeps the message you are replying to readable over bright wallpapers: a glass bubble, a shadow behind it, or colors that follow a photo wallpaper.", bundle: #bundle)
        }
    }
}

private struct InterfaceTimeSection: View {
    @Binding var value: InterfaceSettingsSnapshot
    let state: SettingsViewState

    var body: some View {
        Section {
            Picker("Timestamp format", selection: $value.timestampFormat) {
                ForEach(InterfaceTimestampFormat.allCases) { format in
                    Text(format.title).tag(format)
                }
            }
            .settingsControlAnchor(.timestampFormat, state: state)

            Toggle(
                "Show seconds",
                isOn: $value.includesTimestampSeconds
            )
            .tint(SakuraCordAccentColor.color)
            .settingsControlAnchor(.timestampSeconds, state: state)

            Toggle("Always show timestamps", isOn: $value.alwaysShowsTimestamps)
                .tint(SakuraCordAccentColor.color)
                .settingsControlAnchor(.alwaysShowTimestamps, state: state)
        } header: {
            Text("Timestamps", bundle: #bundle)
        }
    }
}

private struct ChatWallpaperSettingsSection: View {
    let model: AppModel
    let state: SettingsViewState

    private func binding<Value>(
        _ keyPath: WritableKeyPath<ChatWallpaperSettingsSnapshot, Value>
    ) -> Binding<Value> {
        Binding(
            get: { model.chatWallpaperSettings[keyPath: keyPath] },
            set: { newValue in
                var value = model.chatWallpaperSettings
                value[keyPath: keyPath] = newValue
                model.applyChatWallpaperSettings(value)
            }
        )
    }

    var body: some View {
        let settings = model.chatWallpaperSettings
        Section {
            Toggle("Chat wallpapers", isOn: binding(\.isEnabled))
                .tint(SakuraCordAccentColor.color)
                .settingsControlAnchor(.chatWallpaperEnabled, state: state)

            LabeledContent("Default wallpaper") {
                HStack {
                    Picker("Default wallpaper", selection: Binding<ChatWallpaper?>(
                        get: { settings.wallpaper },
                        set: { if let wallpaper = $0 { binding(\.wallpaper).wrappedValue = wallpaper } }
                    )) {
                        ChatWallpaperChoices(photo: settings.photo)
                    }
                    .labelsHidden()
                    .fixedSize()
                    if settings.wallpaper != .plain {
                        Button("Set Photo in Appearance") {
                            state.navigate(
                                to: SettingsDestination(page: .appearance, section: .appearanceTheme),
                                controlID: .chatWallpaperPhoto
                            )
                        }
                    }
                }
            }
            .disabled(!settings.isEnabled)
            .settingsControlAnchor(.chatWallpaper, state: state)

            Toggle("Same wallpaper for all chats", isOn: binding(\.syncsWallpaper))
                .tint(SakuraCordAccentColor.color)
                .disabled(!settings.isEnabled)
                .settingsControlAnchor(.chatWallpaperSync, state: state)

            LabeledContent("Wallpaper tint") {
                HStack {
                    Slider(value: binding(\.tint), in: ChatWallpaperSettingsSnapshot.tintRange) {
                        Text("Wallpaper tint", bundle: #bundle)
                    }
                    .labelsHidden()
                    .tint(SakuraCordAccentColor.color)
                    Text(settings.tint, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
            }
            .disabled(!settings.isEnabled)
            .settingsControlAnchor(.chatWallpaperTint, state: state)

            LabeledContent("Wallpaper blur") {
                HStack {
                    Slider(value: binding(\.blur), in: ChatWallpaperSettingsSnapshot.tintRange) {
                        Text("Wallpaper blur", bundle: #bundle)
                    }
                    .labelsHidden()
                    .tint(SakuraCordAccentColor.color)
                    Text(settings.blur, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
            }
            .disabled(!settings.isEnabled)
            .settingsControlAnchor(.chatWallpaperBlur, state: state)

            Toggle("Same tint and blur for all chats", isOn: binding(\.syncsAppearance))
                .tint(SakuraCordAccentColor.color)
                .disabled(!settings.isEnabled)
                .settingsControlAnchor(.chatWallpaperSyncAppearance, state: state)

            LabeledContent("Chat-specific wallpapers") {
                let customizedChats = Set(settings.channelWallpapers.keys).union(settings.channelAppearances.keys)
                Button("Reset \(customizedChats.count) Chats") {
                    var value = model.chatWallpaperSettings
                    value.channelWallpapers = [:]
                    value.channelAppearances = [:]
                    model.applyChatWallpaperSettings(value)
                }
                .disabled(customizedChats.isEmpty)
                .settingsControlAnchor(.chatWallpaperAppearanceOverrides, state: state)
            }
            .disabled(!settings.isEnabled)
            .settingsControlAnchor(.chatWallpaperOverrides, state: state)
        } header: {
            Text("Chat Wallpaper", bundle: #bundle)
        } footer: {
            Text("Give one chat its own wallpaper from the wallpaper button in its toolbar, or from View › Chat Wallpaper.", bundle: #bundle)
        }
    }
}

private struct OutgoingBubbleColorPicker: View {
    @State private var value = OutgoingBubbleColor.current
    // Remembers the custom colour while another option is chosen.
    @State private var customHex = OutgoingBubbleColor.blurpleHex
    @Environment(\.self) private var environment

    var body: some View {
        LabeledContent("Your bubble color") {
            HStack {
                Picker("Your bubble color", selection: $value) {
                    Text("Blurple", bundle: #bundle).tag(OutgoingBubbleColor.blurple)
                    Text("iMessage", bundle: #bundle).tag(OutgoingBubbleColor.iMessage)
                    Text("SMS", bundle: #bundle).tag(OutgoingBubbleColor.sms)
                    Text("Theme", bundle: #bundle).tag(OutgoingBubbleColor.theme)
                    Text("Custom", bundle: #bundle).tag(OutgoingBubbleColor.custom(customHex))
                }
                .labelsHidden()
                .fixedSize()
                if case .custom = value {
                    ColorPicker("Custom bubble color", selection: custom, supportsOpacity: false)
                        .labelsHidden()
                }
            }
        }
        .task { if case let .custom(hex) = value { customHex = hex } }
        .onChange(of: value) { _, newValue in OutgoingBubbleColor.apply(newValue) }
    }

    private var custom: Binding<Color> {
        Binding(
            get: { Color(hex: customHex) },
            set: { color in
                let resolved = color.resolve(in: environment)
                func byte(_ component: Float) -> UInt32 { UInt32((min(max(component, 0), 1) * 255).rounded()) }
                customHex = byte(resolved.red) << 16 | byte(resolved.green) << 8 | byte(resolved.blue)
                value = .custom(customHex)
            }
        )
    }
}
