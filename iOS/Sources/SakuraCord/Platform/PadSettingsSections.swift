@testable import SakuraCordCore
import MediaPlayer
import SwiftUI

/// The typing, emoji and startup settings of the Mac's General page, on the phone's Chats & Messaging page.
struct PadChatInputSections: View {
    let model: AppModel
    let state: SettingsViewState
    @State private var launchDestination: SettingsLaunchDestination = {
        guard case let .string(value) = SettingsPreferenceStore.shared.value(for: .launchDestination) else {
            return .lastVisitedConversation
        }
        return SettingsLaunchDestination(rawValue: value) ?? .lastVisitedConversation
    }()

    var body: some View {
        Section {
            Picker("Launch destination", selection: $launchDestination) {
                ForEach(SettingsLaunchDestination.allCases) { Text($0.title).tag($0) }
            }
            .settingsControlAnchor(.launchDestination, state: state)
        } header: {
            Text("Startup")
        }
        .onChange(of: launchDestination) { _, value in
            SettingsPreferenceStore.shared.set(.string(value.rawValue), for: .launchDestination)
        }
        GeneralInputSettingsSection(
            value: Binding(get: { model.generalInputSettings }, set: { model.applyGeneralInputSettings($0) }),
            state: state
        )
    }
}

struct PadListeningStatusSection: View {
    @AppStorage(AppleMusicPresence.enabledKey) private var sharesAppleMusic = false

    var body: some View {
        Section {
            Toggle("Share Apple Music", isOn: $sharesAppleMusic)
                .onChange(of: sharesAppleMusic) { _, on in
                    if on { MPMediaLibrary.requestAuthorization { _ in } }
                }
                .padSettingsAnchor(.padListeningStatus)
        } header: {
            Text("Listening Status")
        } footer: {
            Text("Shows the song playing in Apple Music as your Discord status. iOS doesn't let apps see Spotify or other music apps.")
        }
    }
}
