import SwiftUI

/// What Siri, Spotlight and Shortcuts may do with the account, each switched on or off in Settings.
enum AppIntentsCapability: String, CaseIterable, Identifiable {
    case spotlight, readMessages, indexMessages, markRead, sendMessages, editMessages, calls, status, joinServers, friendRequests, addEvents

    static let confirmsSendKey = "dev.sakuracord.app-intents.confirm-send"
    static var confirmsSend: Bool { UserDefaults.standard.object(forKey: confirmsSendKey) as? Bool ?? true }

    var id: Self { self }
    var key: String { "dev.sakuracord.app-intents.\(rawValue)" }
    /// Copying private message text out of the app is the user's choice to make; the rest starts on.
    var isOnByDefault: Bool { self != .indexMessages }
    var isAllowed: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? isOnByDefault }

    /// Refuses the intent while its switch is off.
    func check() throws {
        guard isAllowed else { throw SakuraCordIntentError("Turn on “\(title)” in SakuraCord’s App Intents settings first.") }
    }

    var title: String {
        switch self {
        case .spotlight: String(localized: "Show in Spotlight")
        case .readMessages: String(localized: "Read Messages")
        case .indexMessages: String(localized: "Search Messages in Spotlight")
        case .markRead: String(localized: "Mark as Read")
        case .sendMessages: String(localized: "Send Messages")
        case .editMessages: String(localized: "Edit and Unsend Messages")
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
        case .readMessages: String(localized: "Search your messages, find the latest one someone sent you, and see which conversations are unread.")
        case .indexMessages: String(localized: "Find messages by what they’re about. Keeps the text of recently loaded messages, DMs included, in this iPhone’s search index. Needs Read Messages.")
        case .markRead: String(localized: "Mark a DM or channel read, or unread from a message onward.")
        case .sendMessages: String(localized: "Send, schedule or draft a message, with files if you like, to a DM or channel.")
        case .editMessages: String(localized: "Change or delete a message you sent. Siri always asks before deleting.")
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
                Text("Ask in your own words, like “Tell Alex on SakuraCord I’m running late”, then “Unsend that”. When one is off, Siri can't do it and tells you why.")
            }

            Section {
                Toggle(isOn: $confirmsSend) {
                    Text("Confirm Before Sending")
                    Text("The Send Message shortcut, and edits, ask you first. Siri shows its own card when you ask it to send. The Message People shortcut never asks.")
                }
            }
            .disabled(!sendsMessages)

            SiriAccessSection(model: model)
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
        _isOn = AppStorage(wrappedValue: capability.isOnByDefault, capability.key)
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(capability.title)
            Text(capability.detail)
        }
        .onChange(of: isOn) {
            switch capability {
            case .spotlight: Task { await ConversationSpotlightIndex.update(model.intentConversations()) }
            case .readMessages, .indexMessages: Task { await MessageSpotlightIndex.update(model: model) }
            default: break
            }
        }
    }
}
