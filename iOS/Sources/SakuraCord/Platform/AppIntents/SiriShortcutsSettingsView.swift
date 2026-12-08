import AppIntents
import SwiftUI

/// What Siri, Spotlight and Shortcuts may do with the account.
enum SiriShortcutsSettings {
    static let readsMessagesKey = "dev.sakuracord.siri-reads-messages"
    static let confirmsSendKey = "dev.sakuracord.siri-confirms-send"

    // Unset keys read as on, matching the toggles' defaults.
    static var readsMessages: Bool { UserDefaults.standard.object(forKey: readsMessagesKey) as? Bool ?? true }
    static var confirmsSend: Bool { UserDefaults.standard.object(forKey: confirmsSendKey) as? Bool ?? true }
}

/// The phone's Siri & Shortcuts page.
struct SiriShortcutsSettingsView: View {
    let state: SettingsViewState
    @AppStorage(SiriShortcutsSettings.readsMessagesKey) private var readsMessages = true
    @AppStorage(SiriShortcutsSettings.confirmsSendKey) private var confirmsSend = true

    var body: some View {
        SettingsPageForm(page: .siriShortcuts, state: state) {
            Section {
                ShortcutsLink()
                    .shortcutsLinkStyle(.automaticOutline)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            } footer: {
                Text("Ask Siri things like “What was sent to me in General on SakuraCord” or “Join call in Alex on SakuraCord”, or find them in Spotlight.")
            }

            Section {
                Toggle(isOn: $readsMessages) {
                    Text("Read Messages")
                    Text("Lets Siri and Shortcuts read your latest messages and add the events in them to Calendar or Reminders.")
                }
                Toggle(isOn: $confirmsSend) {
                    Text("Confirm Before Sending")
                    Text("Siri asks before sending a message for you. Shortcuts that send without asking need this off.")
                }
            } header: {
                Text("Permissions")
            }
        }
        .tint(PadAccent.vivid)
    }
}
