import AppIntents
import EventKit
import Foundation
import SakuraCordModels

struct SendMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Send Message"
    static let description = IntentDescription("Sends a message, with an optional file, to a DM or channel.")

    @Parameter(title: "Conversation") var conversation: ConversationEntity
    @Parameter(title: "Message", inputOptions: .init(multiline: true)) var message: String
    @Parameter(title: "File") var file: IntentFile?
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Send \(\.$message) to \(\.$conversation)") { \.$file }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.sendMessages.check()
        // Siri can mishear a recipient, and a sent message can't be recalled from here.
        if AppIntentsCapability.confirmsSend {
            try await requestConfirmation(actionName: .send, dialog: "Send “\(message)” to \(conversation.name)?")
        }
        let channel = try await model.intentChannel(conversation)
        let attachments = try file.map { [ForumPostAttachment(url: try $0.uploadableCopy())] } ?? []
        let sent = await model.sendChannelMessage(
            channelID: channel.id,
            content: message,
            replyTo: nil,
            replyPreview: nil,
            attachments: attachments,
            clearsComposer: false
        )
        guard sent else { throw SakuraCordIntentError("Discord didn’t accept the message.") }
        return .result(dialog: "Sent to \(conversation.name).")
    }
}

struct JoinCallIntent: AppIntent {
    static let title: LocalizedStringResource = "Join Call"
    static let description = IntentDescription("Joins a voice channel, or joins or starts a call in a DM.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Conversation") var conversation: ConversationEntity
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        try AppIntentsCapability.calls.check()
        // Siri can mishear a name, and starting a call rings the other person at once.
        try await requestConfirmation(actionName: .call, dialog: "Call \(conversation.name)?")
        let channel = try await model.intentChannel(conversation)
        guard model.canJoinVoice(channel) else { throw SakuraCordIntentError("You can’t call in \(conversation.name).") }
        // The model reports a failed or declined join through state, not a thrown error.
        model.voiceErrorMessage = nil
        if channel.kind == .voice {
            await model.joinVoice(channel)
        } else if model.joinablePrivateCall(in: channel.id) != nil {
            await model.joinPrivateCall(in: channel)
        } else {
            await model.startPrivateCall(in: channel)
        }
        guard model.activeVoiceChannel?.id == channel.id, model.voiceErrorMessage == nil else {
            throw SakuraCordIntentError("\(model.voiceErrorMessage ?? String(localized: "Couldn’t join the call in \(conversation.name)."))")
        }
        return .result()
    }
}

struct SendFriendRequestIntent: AppIntent {
    static let title: LocalizedStringResource = "Send Friend Request"
    static let description = IntentDescription("Sends a friend request to a Discord username.")

    @Parameter(title: "Username") var username: String
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.friendRequests.check()
        guard case let .valid(tag, name, discriminator) = FriendsListPolicy.parseUsername(username) else {
            throw SakuraCordIntentError("\(FriendsListPolicy.usernameFailureMessage)")
        }
        guard model.snapshot != nil else { throw SakuraCordIntentError.signedOut }
        do {
            try await model.accountSession().provider.sendFriendRequest(username: name, discriminator: discriminator, note: nil)
        } catch RelationshipActionError.strangerConfirmationRequired {
            // Discord answers an unknown username this way, as the Add Friend screen shows.
            throw SakuraCordIntentError("\(FriendsListPolicy.usernameFailureMessage)")
        }
        return .result(dialog: "Friend request sent to \(tag).")
    }
}

struct JoinServerIntent: AppIntent {
    static let title: LocalizedStringResource = "Join Server"
    static let description = IntentDescription("Joins a server from an invite code or link.")
    // Joining can hand off to onboarding or verification, which need the app.
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Invite Code or Link") var invite: String
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        try AppIntentsCapability.joinServers.check()
        guard let reference = ServerInviteReference(invite) else { throw SakuraCordIntentError("That isn’t a Discord invite.") }
        guard model.snapshot != nil else { throw SakuraCordIntentError.signedOut }
        let loaded = try await model.accountSession().provider.serverInvite(reference)
        model.serverInvites.entries[reference] = .init(invite: loaded, updatedAt: .now)
        guard await model.activateServerInvite(reference) else {
            let reason = model.serverInvites.entries[reference]?.error ?? String(localized: "Couldn’t join that server.")
            throw SakuraCordIntentError("\(reason)")
        }
        return .result()
    }
}

/// Answers "what did they send me": the newest message, optionally from one person or only with files.
struct FindLatestMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Latest Message"
    static let description = IntentDescription("Finds the newest message in a conversation, and the files attached to it.")

    @Parameter(title: "Conversation") var conversation: ConversationEntity
    @Parameter(title: "From", description: "A username or display name.") var sender: String?
    @Parameter(title: "Only With Files", default: false) var onlyWithFiles: Bool
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Find the latest message in \(\.$conversation)") {
            \.$sender
            \.$onlyWithFiles
        }
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        try AppIntentsCapability.readMessages.check()
        let channel = try await model.intentChannel(conversation, opensDirectMessage: false)
        let page = try await model.accountSession().provider.messages(in: channel.id, before: nil, limit: 50)
        let currentUserID = model.currentUser?.id
        guard let message = page.messages
            .filter({ matches($0, currentUserID: currentUserID) })
            .max(by: { $0.timestamp < $1.timestamp })
        else {
            throw SakuraCordIntentError("No matching message in \(conversation.name).")
        }
        let links = message.attachments.map { "\($0.filename): \($0.url.absoluteString)" }
        let summary = ([message.content] + links).filter { !$0.isEmpty }.joined(separator: "\n")
        // Siri reads the dialog aloud, so it names files instead of reading their long CDN links.
        let spoken = ([message.content] + message.attachments.map(\.filename)).filter { !$0.isEmpty }.joined(separator: ", ")
        return .result(value: summary, dialog: "\(message.author.displayName) sent: \(spoken)")
    }

    /// Without a sender, "what was sent to me" means anyone but the user.
    private func matches(_ message: Message, currentUserID: UserID?) -> Bool {
        // Calls, pins and joins arrive as messages with nothing to read out.
        if message.attachments.isEmpty, onlyWithFiles || message.content.isEmpty { return false }
        guard let sender = sender?.trimmingCharacters(in: .whitespaces).trimmingPrefix("@"), !sender.isEmpty else {
            return message.author.id != currentUserID
        }
        return message.author.username.localizedCaseInsensitiveCompare(String(sender)) == .orderedSame
            || message.author.displayName.localizedStandardContains(sender)
    }
}

/// Turns the newest message that mentions a date into a calendar event or reminder.
struct AddMessageEventIntent: AppIntent {
    enum Destination: String, AppEnum {
        case calendar, reminders
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Destination"
        static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
            .calendar: "Calendar", .reminders: "Reminders",
        ]
    }

    static let title: LocalizedStringResource = "Add Event from Message"
    static let description = IntentDescription("Adds the newest message that mentions a date to Calendar or Reminders.")

    @Parameter(title: "Conversation") var conversation: ConversationEntity
    @Parameter(title: "Add To", default: .calendar) var destination: Destination
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Add the event from \(\.$conversation) to \(\.$destination)")
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.addEvents.check()
        let channel = try await model.intentChannel(conversation, opensDirectMessage: false)
        let page = try await model.accountSession().provider.messages(in: channel.id, before: nil, limit: 50)
        let detector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        guard let (message, match, start) = page.messages.sorted(by: { $0.timestamp > $1.timestamp }).lazy.compactMap({ message in
            detector.firstMatch(in: message.content, range: NSRange(message.content.startIndex..., in: message.content))
                .flatMap { match in Self.date(of: match, in: message).map { (message, match, $0) } }
        }).first(where: { $0.2 > .now }) else {
            throw SakuraCordIntentError("No message in \(conversation.name) mentions an upcoming date.")
        }
        let title = message.content.split(whereSeparator: \.isNewline).first.map(String.init) ?? message.content
        let store = EKEventStore()
        switch destination {
        case .calendar:
            guard try await store.requestWriteOnlyAccessToEvents() else { throw SakuraCordIntentError("SakuraCord can’t add to Calendar.") }
            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = start
            event.endDate = start.addingTimeInterval(match.duration > 0 ? match.duration : 3600)
            event.calendar = store.defaultCalendarForNewEvents
            try store.save(event, span: .thisEvent)
        case .reminders:
            guard try await store.requestFullAccessToReminders() else { throw SakuraCordIntentError("SakuraCord can’t add to Reminders.") }
            let reminder = EKReminder(eventStore: store)
            reminder.title = title
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: start)
            reminder.calendar = store.defaultCalendarForNewReminders()
            try store.save(reminder, commit: true)
        }
        return .result(dialog: "Added “\(title)” on \(start.formatted(date: .abbreviated, time: .shortened)).")
    }

    /// NSDataDetector reads "tomorrow" from today; in an older message it means the day after it was sent.
    /// shortcut: weekday names ("Friday") are still read from today; resolve them against the message if that misleads.
    static func date(of match: NSTextCheckingResult, in message: Message) -> Date? {
        guard let date = match.date, let range = Range(match.range, in: message.content) else { return nil }
        guard message.content[range].contains(/(?i)\b(today|tonight|tomorrow|yesterday)\b/) else { return date }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: message.timestamp)).day ?? 0
        return calendar.date(byAdding: .day, value: days, to: date)
    }
}

private extension IntentFile {
    /// The uploader reads from disk after `perform` returns, when the system may have removed the original.
    func uploadableCopy() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: filename)
        try data.write(to: url)
        return url
    }
}
