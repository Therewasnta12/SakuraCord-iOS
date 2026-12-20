import SwiftUI

struct ExperimentsSettingsPage: View {
    let state: SettingsViewState
    @AppStorage("settings.experiments.timelineGPUDrawing") private var timelineGPUDrawing = false
    @AppStorage("settings.experiments.attachmentStack") private var attachmentStack = false

    var body: some View {
        SettingsPageForm(page: .experiments, state: state) {
            Section {
                Toggle("Metal-accelerated timeline drawing", isOn: $timelineGPUDrawing)
                    .tint(SakuraCordAccentColor.color)
                    .settingsControlAnchor(.timelineGPUDrawing, state: state)
                    .help("Hand message timeline drawing to the GPU instead of the main thread. Reopen a chat to apply.")
                Toggle("Stack attachments", isOn: $attachmentStack)
                    .tint(SakuraCordAccentColor.color)
                    .settingsControlAnchor(.attachmentStack, state: state)
                    .help("Show a message's photos and videos as a swipeable stack with a button to expand them all.")
            } header: {
                Text("Rendering", bundle: #bundle)
            } footer: {
                Text("Experimental. Reopen a chat after changing this.", bundle: #bundle)
            }
        }
    }
}
