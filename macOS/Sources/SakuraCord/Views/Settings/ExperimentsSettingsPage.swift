import SwiftUI

struct ExperimentsSettingsPage: View {
    let state: SettingsViewState
    @AppStorage("settings.experiments.timelineGPUDrawing") private var timelineGPUDrawing = false

    var body: some View {
        SettingsPageForm(page: .experiments, state: state) {
            Section {
                Toggle("Metal-accelerated timeline drawing", isOn: $timelineGPUDrawing)
                    .tint(SakuraCordAccentColor.color)
                    .settingsControlAnchor(.timelineGPUDrawing, state: state)
                    .help("Hand message timeline drawing to the GPU instead of the main thread. Reopen a chat to apply.")
            } header: {
                Text("Rendering", bundle: #bundle)
            } footer: {
                Text("Experimental. Reopen a chat after changing this.", bundle: #bundle)
            }
        }
    }
}
