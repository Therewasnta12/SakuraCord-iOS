@testable import SakuraCordCore
import Intents
import SakuraCordModels
import SwiftUI

/// The Focus Sync controls on the Experimental page.
struct FocusSyncSection: View {
    @AppStorage(FocusSync.Key.enabled, store: FocusSync.defaults) private var syncsFocus = false
    @AppStorage(FocusSync.Key.focusedStatus, store: FocusSync.defaults) private var focusedStatus = PresenceStatus.dnd
    @AppStorage(FocusSync.Key.mutesNotifications, store: FocusSync.defaults) private var mutesWhileFocused = false
    @State private var focusAuthorization = INFocusStatusCenter.default.authorizationStatus
    @Environment(\.openURL) private var openURL

    private var isDenied: Bool { focusAuthorization == .denied || focusAuthorization == .restricted }

    var body: some View {
        Section {
            Toggle("Sync status with Focus", isOn: $syncsFocus)
                .padSettingsAnchor(.padFocusSync)
                .disabled(isDenied)
                .onChange(of: syncsFocus) { _, on in
                    if on, focusAuthorization == .notDetermined {
                        Task { focusAuthorization = await FocusSync.requestAuthorization() }
                    }
                    FocusSync.shared.refresh()
                }
            if isDenied {
                Label("SakuraCord can't see your Focus. Allow Focus Status for SakuraCord in iOS Settings.", systemImage: "exclamationmark.triangle.fill")
            }
            if syncsFocus, focusAuthorization == .authorized, INFocusStatusCenter.default.focusStatus.isFocused == nil {
                Label("iOS isn't sharing whether a Focus is on. Turn on Share Focus Status in Settings > Focus > Focus Status, and for SakuraCord.", systemImage: "exclamationmark.triangle.fill")
            }
            Picker("Status while focused", selection: $focusedStatus) {
                Text("Do Not Disturb").tag(PresenceStatus.dnd)
                Text("Idle").tag(PresenceStatus.idle)
                Text("Invisible").tag(PresenceStatus.invisible)
            }
            .disabled(!syncsFocus)
            Toggle("Mute SakuraCord notifications while focused", isOn: $mutesWhileFocused)
                .disabled(!syncsFocus)
            if syncsFocus, FocusSync.shared.isFocused {
                LabeledContent("Now", value: FocusSync.shared.appliedStatus.map { "Focused — status set to \(label($0))" } ?? "Focused")
            }
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .accessibilityHint("Opens iOS Settings, where Focus Status and Focus Filters are set.")
        } header: {
            Text("Focus Sync")
        } footer: {
            Text("Sets your Discord status while a Focus is on and restores it when the Focus ends. To pick a status per Focus, add the SakuraCord Status filter in Settings > Focus > a Focus > Focus Filters.")
        }
    }

    private func label(_ status: PresenceStatus) -> String {
        switch status {
        case .dnd: "DND"
        case .idle: "Idle"
        case .invisible: "Invisible"
        case .online: "Online"
        case .offline: "Offline"
        }
    }
}
