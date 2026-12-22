import AppIntents
import GeoToolbox
import SakuraCordModels

/// Who a message goes to. Apple's documentation also lists a conversation case, but Xcode 27.2 rejects it and
/// then exports none of the app's intents, so channels go through `SendMessageIntent`.
@UnionValue
enum MessageDestination {
    case messagePerson(MessagePersonEntity)
    case messagePeople([MessagePersonEntity])
}

@AppIntent(schema: .messages.sendMessage)
struct MessagePeopleIntent {
    static let title: LocalizedStringResource = "Message People"
    static let description = IntentDescription("Sends a message, with files if you like, to a friend or group DM, now or at a later time.")

    var content: AttributedString?
    var destination: MessageDestination
    var subject: AttributedString?
    var attachments: [IntentFile]
    var audioMessage: IntentFile?
    var locations: [GeoToolbox.PlaceDescriptor]
    var links: [URL]
    var scheduledDate: Date?
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[MessageEntity]> & ProvidesDialog {
        try AppIntentsCapability.sendMessages.check()
        guard locations.isEmpty else { throw SakuraCordIntentError.locationsUnsupported }
        let text = messageText(subject: subject, content: content, links: links)
        let files = attachments + [audioMessage].compactMap(\.self)
        guard !text.isEmpty || !files.isEmpty else { throw SakuraCordIntentError("There’s nothing to send.") }
        // Discord's scheduled messages are text only, and sending the files now instead would surprise.
        guard scheduledDate == nil || files.isEmpty else { throw SakuraCordIntentError("Discord can’t schedule a message with files.") }
        let name = model.intentName(of: destination)
        // Siri can mishear a recipient, and a sent message can't be recalled from here.
        if AppIntentsCapability.confirmsSend {
            try await requestConfirmation(
                actionName: .send,
                dialog: text.isEmpty ? "Send \(files.count) files to \(name)?" : "Send “\(text)” to \(name)?"
            )
        }
        let channel = try await model.intentChannel(destination)
        if let scheduledDate {
            _ = try await model.accountSession().provider.scheduleMessage(text, in: channel.id, replyTo: nil, at: scheduledDate)
            return .result(value: [], dialog: "Scheduled for \(scheduledDate.formatted(date: .abbreviated, time: .shortened)).")
        }
        let message = try await model.intentSend(text, files: files, in: channel)
        // Handed back so "edit that" and "unsend my last message" know which one is meant.
        return .result(value: model.intentEntities([message].compactMap(\.self)), dialog: "Sent to \(name).")
    }
}

@AppIntent(schema: .messages.draftMessage)
struct DraftMessageIntent {
    static let title: LocalizedStringResource = "Draft Message"
    static let description = IntentDescription("Opens a conversation with a message written but not sent.")
    static let supportedModes: IntentModes = .foreground

    var destination: MessageDestination?
    var subject: AttributedString?
    var content: AttributedString?
    var attachments: [IntentFile]
    var audioMessage: IntentFile?
    var locations: [GeoToolbox.PlaceDescriptor]
    var links: [URL]
    var scheduledDate: Date?
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        try AppIntentsCapability.sendMessages.check()
        guard locations.isEmpty else { throw SakuraCordIntentError.locationsUnsupported }
        guard scheduledDate == nil else { throw SakuraCordIntentError("A draft can’t hold a send time. Choose one in SakuraCord when you send it.") }
        guard model.snapshot != nil else { throw SakuraCordIntentError.signedOut }
        var existing = model.draft
        if let destination {
            let channel = try await model.intentChannel(destination)
            if model.selectedChannelID != channel.id {
                existing = await model.storedDraft(in: channel.id, account: model.accountSession())
                try await model.intentOpen(channel.id)
            }
        }
        let text = messageText(subject: subject, content: content, links: links)
        // Added after what is already written there, never over it.
        if !text.isEmpty { model.updateDraft([existing, text].filter { !$0.isEmpty }.joined(separator: "\n")) }
        let files = try (attachments + [audioMessage].compactMap(\.self)).map { try $0.uploadableCopy() }
        if !files.isEmpty, !(await model.addComposerAttachments(files, to: .channel)) {
            throw SakuraCordIntentError("You can’t attach files here.")
        }
        return .result()
    }
}

@AppIntent(schema: .messages.editSentMessage)
struct EditSentMessageIntent {
    static let title: LocalizedStringResource = "Edit Message"
    static let description = IntentDescription("Changes the text of a message you sent.")

    var message: MessageEntity
    var content: AttributedString
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.editMessages.check()
        let sent = try await model.intentOwnMessage(message.id)
        let text = String(content.characters)
        if AppIntentsCapability.confirmsSend {
            try await requestConfirmation(actionName: .do, dialog: "Change “\(sent.content)” to “\(text)”?")
        }
        guard await model.edit(sent, content: text) != nil else { throw SakuraCordIntentError("Discord didn’t accept the edit.") }
        return .result(dialog: "Edited.")
    }
}

@AppIntent(schema: .messages.unsendMessage)
struct UnsendMessageIntent {
    static let title: LocalizedStringResource = "Unsend Message"
    static let description = IntentDescription("Deletes a message you sent, for everyone.")

    var message: MessageEntity
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppIntentsCapability.editMessages.check()
        let sent = try await model.intentOwnMessage(message.id)
        // Always asked: a deleted message can't be brought back.
        try await requestConfirmation(
            actionName: .do,
            dialog: "Delete “\(sent.content.isEmpty ? String(localized: "your message") : sent.content)” in \(message.conversation.name) for everyone?"
        )
        // The model reports a failed delete through state, not a thrown error.
        model.errorMessage = nil
        await model.delete(sent)
        if let reason = model.errorMessage { throw SakuraCordIntentError("\(reason)") }
        return .result(dialog: "Deleted.")
    }
}

@AppIntent(schema: .messages.setMessageReadStatus)
struct SetMessageReadStatusIntent {
    static let title: LocalizedStringResource = "Set Message Read Status"
    static let description = IntentDescription("Marks a conversation read, or unread from a message onward.")

    var message: MessageEntity
    var isRead: Bool
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        try AppIntentsCapability.markRead.check()
        let target = try await model.intentMessage(message.id)
        if isRead {
            model.markConversationRead(channelID: target.channelID)
        } else {
            // Discord keeps one read position per conversation, and the app moves it back only in the open one.
            try await model.intentOpen(target.channelID)
            model.markMessageAndFollowingUnread(target)
        }
        return .result()
    }
}

private func messageText(subject: AttributedString?, content: AttributedString?, links: [URL]) -> String {
    ([subject, content].compactMap { $0.map { String($0.characters) } } + links.map(\.absoluteString))
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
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

extension AppModel {
    func intentName(of destination: MessageDestination) -> String {
        switch destination {
        case let .messagePerson(person): person.name
        case let .messagePeople(people): people.map(\.name).formatted(.list(type: .and))
        }
    }

    func intentChannel(_ destination: MessageDestination) async throws -> Channel {
        switch destination {
        case let .messagePerson(person): try await intentChannel(peopleIDs: [person.id])
        case let .messagePeople(people): try await intentChannel(peopleIDs: people.map(\.id))
        }
    }

    /// The sent message, or nil when Discord confirmed it but the app has since let go of it.
    func intentSend(_ text: String, files: [IntentFile], in channel: Channel) async throws -> Message? {
        let nonce = ClientNonce.make()
        let sent = await sendChannelMessage(
            channelID: channel.id,
            content: text,
            replyTo: nil,
            replyPreview: nil,
            attachments: try files.map { ForumPostAttachment(url: try $0.uploadableCopy()) },
            clearsComposer: false,
            nonce: nonce
        )
        guard sent else { throw SakuraCordIntentError("Discord didn’t accept the message.") }
        return intentLoadedMessages().first { $0.nonce == nonce }
    }

    /// One person's DM, or the group DM with exactly these people. Never creates a group.
    func intentChannel(peopleIDs: [String]) async throws -> Channel {
        let wanted = Set(peopleIDs)
        if wanted.count == 1, let id = wanted.first {
            guard let user = intentPeople().first(where: { $0.id.description == id }) else { throw SakuraCordIntentError.conversationUnavailable }
            return try await intentChannel(intentConversation(with: user))
        }
        guard let snapshot else { throw SakuraCordIntentError.signedOut }
        let group = snapshot.channels
            .filter { $0.kind == .groupDirectMessage && Set($0.recipients.map(\.id.description)) == wanted }
            .max { $0.lastActivityDate < $1.lastActivityDate }
        guard let group else { throw SakuraCordIntentError("You have no group with exactly those people.") }
        return group
    }

    /// Teaches Siri who the user writes to by hand. The text is left out, as Apple advises.
    func donateSend(in channelID: ChannelID?) {
        guard AppIntentsCapability.sendMessages.isAllowed,
              let channel = snapshot?.channels.first(where: { $0.id == channelID }), channel.isListedDirectMessage
        else { return }
        let people = channel.recipients.map { MessagePersonEntity($0, nickname: friendNickname(for: $0.id)) }
        guard let first = people.first else { return }
        let intent = MessagePeopleIntent()
        intent.destination = people.count == 1 ? .messagePerson(first) : .messagePeople(people)
        // A lost donation only costs a suggestion.
        Task { try? await intent.donate() }
    }

    /// Opens a conversation and waits until it is the one on screen.
    func intentOpen(_ channelID: ChannelID) async throws {
        guard selectedChannelID != channelID else { return }
        navigate(to: channelID)
        await guildActivationTask?.value
        guard selectedChannelID == channelID else { throw SakuraCordIntentError.conversationUnavailable }
    }

    /// A moderator can delete other people's messages, but "unsend" only ever means the user's own.
    func intentOwnMessage(_ entityID: String) async throws -> Message {
        let message = try await intentMessage(entityID)
        guard message.author.id == currentUser?.id else { throw SakuraCordIntentError("You can only change messages you sent.") }
        return message
    }
}

extension SakuraCordIntentError {
    static let locationsUnsupported = SakuraCordIntentError("Discord messages can’t carry a location.")
}
