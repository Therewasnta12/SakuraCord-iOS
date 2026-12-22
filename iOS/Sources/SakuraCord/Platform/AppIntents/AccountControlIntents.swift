@testable import SakuraCordCore
import AppIntents
import SakuraCordModels

/// A choice in Shortcuts and Siri; "Invisible" shows you offline to everyone.
enum StatusChoice: String, AppEnum {
    case online, idle, doNotDisturb, invisible

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Status"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .online: DisplayRepresentation(title: "Online", image: .init(systemName: "circle.fill")),
        .idle: DisplayRepresentation(title: "Idle", image: .init(systemName: "moon.fill")),
        .doNotDisturb: DisplayRepresentation(title: "Do Not Disturb", image: .init(systemName: "minus.circle.fill")),
        .invisible: DisplayRepresentation(title: "Invisible", image: .init(systemName: "circle.dotted")),
    ]

    var presence: PresenceStatus {
        switch self {
        case .online: .online
        case .idle: .idle
        case .doNotDisturb: .dnd
        case .invisible: .invisible
        }
    }
}

/// Whether a call control should end up on or off, or flip.
enum CallToggle: String, AppEnum {
    case on, off, toggle

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Setting"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .on: "On", .off: "Off", .toggle: "Toggle",
    ]

    /// Whether the control must flip to reach this setting from `current`.
    func flips(from current: Bool) -> Bool {
        switch self {
        case .on: !current
        case .off: current
        case .toggle: true
        }
    }
}

struct SetStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Status"
    static let description = IntentDescription("Changes your status to Online, Idle, Do Not Disturb or Invisible.")

    @Parameter(title: "Status") var status: StatusChoice
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Set my status to \(\.$status)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.status.check()
        guard model.snapshot != nil else { throw SakuraCordIntentError.signedOut }
        await model.updateStatus(status.presence)
        return .result(dialog: "Your status is \(String(localized: status.localizedName)).")
    }
}

struct MuteInCallIntent: AppIntent {
    static let title: LocalizedStringResource = "Mute in Call"
    static let description = IntentDescription("Mutes or unmutes your microphone in the call you are in.")

    @Parameter(title: "Mute", default: .toggle) var setting: CallToggle
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Set mute to \(\.$setting) in my call") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.calls.check()
        guard model.activeVoiceChannel != nil else { throw SakuraCordIntentError.notInCall }
        if setting.flips(from: model.isVoiceMuted) { await model.toggleVoiceMute() }
        return .result(dialog: model.isVoiceMuted ? "Muted." : "Unmuted.")
    }
}

struct DeafenInCallIntent: AppIntent {
    static let title: LocalizedStringResource = "Deafen in Call"
    static let description = IntentDescription("Deafens or undeafens you, so you stop or start hearing the call.")

    @Parameter(title: "Deafen", default: .toggle) var setting: CallToggle
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Set deafen to \(\.$setting) in my call") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.calls.check()
        guard model.activeVoiceChannel != nil else { throw SakuraCordIntentError.notInCall }
        if setting.flips(from: model.isVoiceDeafened) { await model.toggleVoiceDeafen() }
        return .result(dialog: model.isVoiceDeafened ? "Deafened." : "Undeafened.")
    }
}

struct LeaveVoiceCallIntent: AppIntent {
    static let title: LocalizedStringResource = "Leave Call"
    static let description = IntentDescription("Leaves the voice channel or call you are in.")

    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.calls.check()
        guard let channel = model.activeVoiceChannel else { throw SakuraCordIntentError.notInCall }
        await model.leaveVoice()
        return .result(dialog: "Left \(channel.name).")
    }
}

struct MarkConversationReadIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark Conversation as Read"
    static let description = IntentDescription("Marks a DM or channel as read, which clears its unread badge.")

    @Parameter(title: "Conversation") var conversation: ConversationEntity
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Mark \(\.$conversation) as read") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.markRead.check()
        let channel = try await model.intentChannel(conversation, opensDirectMessage: false)
        guard model.canMarkConversationRead(channelID: channel.id) else {
            return .result(dialog: "\(conversation.name) is already read.")
        }
        model.markConversationRead(channelID: channel.id)
        return .result(dialog: "Marked \(conversation.name) as read.")
    }
}

/// "Do I have anything waiting": the conversations with unread messages, newest first, for Siri to count and Shortcuts to loop over.
struct UnreadConversationsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Unread Conversations"
    static let description = IntentDescription("Lists the DMs and channels that have unread messages.")

    @Parameter(title: "Direct Messages Only", default: false) var directMessagesOnly: Bool
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Get unread conversations") { \.$directMessagesOnly }
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[ConversationEntity]> & ProvidesDialog {
        try AppIntentsCapability.readMessages.check()
        guard model.snapshot != nil else { throw SakuraCordIntentError.signedOut }
        let unread = model.intentUnreadConversations(directMessagesOnly: directMessagesOnly)
        guard !unread.isEmpty else { return .result(value: [], dialog: "You’re all caught up.") }
        let names = unread.prefix(3).map(\.name).formatted(.list(type: .and))
        let more = unread.count > 3 ? " and \(unread.count - 3) more" : ""
        return .result(value: unread, dialog: "\(unread.count) unread: \(names)\(more).")
    }
}

extension StatusChoice {
    var localizedName: LocalizedStringResource {
        switch self {
        case .online: "Online"
        case .idle: "Idle"
        case .doNotDisturb: "Do Not Disturb"
        case .invisible: "Invisible"
        }
    }
}

extension SakuraCordIntentError {
    static let notInCall = SakuraCordIntentError("You’re not in a call.")
}

extension AppModel {
    func intentUnreadConversations(directMessagesOnly: Bool) -> [ConversationEntity] {
        guard let snapshot else { return [] }
        let unreadIDs = Set(snapshot.channels.filter { channel in
            readState.unread(channelID: channel.id)
                && (!directMessagesOnly || channel.guildID == nil)
        }.map(Self.intentID(for:)))
        return intentConversations().filter { unreadIDs.contains($0.id) }
    }
}
