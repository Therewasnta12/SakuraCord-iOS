import SwiftUI

/// What Siri, Spotlight and Shortcuts may do with the account, each switched on or off in Settings.
enum AppIntentsCapability: String, CaseIterable, Identifiable {
    case spotlight, readMessages, markRead, sendMessages, calls, status, joinServers, friendRequests, addEvents

    static let confirmsSendKey = "dev.sakuracord.app-intents.confirm-send"
    // Unset keys read as on, matching the toggles' defaults.
    static var confirmsSend: Bool { UserDefaults.standard.object(forKey: confirmsSendKey) as? Bool ?? true }

    var id: Self { self }
    var key: String { "dev.sakuracord.app-intents.\(rawValue)" }
    var isAllowed: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// Refuses the intent while its switch is off.
    func check() throws {
        guard isAllowed else { throw SakuraCordIntentError("Turn on “\(title)” in SakuraCord’s App Intents settings first.") }
    }

    var title: String {
        switch self {
        case .spotlight: String(localized: "Show in Spotlight")
        case .readMessages: String(localized: "Read Messages")
        case .markRead: String(localized: "Mark as Read")
        case .sendMessages: String(localized: "Send Messages")
        case .calls: String(localized: "Join and Start Calls")
        case .status: String(localized: "Change Status")
        case .joinServers: String(localized: "Join Servers")
        case .friendRequests: String(localized: "Send Friend Requests")
        case .addEvents: String(localized: "Add Events")
        }
    }

    var detail: String {
        switch self {
        case .spotlight: String(localized: "List your DMs, channels and friends in Spotlight, and let Siri find them by name.")
        case .readMessages: String(localized: "Find the latest message or file someone sent you, and see which conversations are unread.")
        case .markRead: String(localized: "Clear a DM or channel’s unread badge.")
        case .sendMessages: String(localized: "Send a message, with a file if you like, to a DM or channel.")
        case .calls: String(localized: "Join, start or leave a call, and mute or deafen yourself in it.")
        case .status: String(localized: "Switch between Online, Idle, Do Not Disturb and Invisible.")
        case .joinServers: String(localized: "Join a server from an invite code or link.")
        case .friendRequests: String(localized: "Send a friend request to a username.")
        case .addEvents: String(localized: "Add a date from your messages to Calendar or Reminders.")
        }
    }
}

/// The phone's App Intents page.
struct AppIntentsSettingsView: View {
    let model: AppModel
    let state: SettingsViewState
    @AppStorage(AppIntentsCapability.sendMessages.key) private var sendsMessages = true
    @AppStorage(AppIntentsCapability.confirmsSendKey) private var confirmsSend = true

    var body: some View {
        SettingsPageForm(page: .appIntents, state: state) {
            Section {
                ForEach(AppIntentsCapability.allCases) { CapabilityToggle(capability: $0, model: model) }
            } header: {
                Text("Allow Siri and Apple Intelligence To")
            } footer: {
                Text("Ask things like “What was sent to me in General on SakuraCord” or “Join call in Alex on SakuraCord”. When one is off, Siri can't do it and tells you why.")
            }

            Section {
                Toggle(isOn: $confirmsSend) {
                    Text("Confirm Before Sending")
                    Text("Siri asks before sending a message for you. Shortcuts that send without asking need this off.")
                }
            }
            .disabled(!sendsMessages)
        }
        .tint(PadAccent.vivid)
    }
}

private struct CapabilityToggle: View {
    let capability: AppIntentsCapability
    let model: AppModel
    @AppStorage private var isOn: Bool

    init(capability: AppIntentsCapability, model: AppModel) {
        self.capability = capability
        self.model = model
        _isOn = AppStorage(wrappedValue: true, capability.key)
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(capability.title)
            Text(capability.detail)
        }
        .onChange(of: isOn) {
            if capability == .spotlight { Task { await ConversationSpotlightIndex.update(model.intentConversations()) } }
        }
    }
}
