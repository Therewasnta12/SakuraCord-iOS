import AppIntents
import CoreTransferable
import GeoToolbox
import LinkPresentation
import SakuraCordModels

// The `.messages` schemas are what lets Siri understand a request in anyone's own words, instead of a fixed phrase.

@AppEntity(schema: .messages.messagePerson)
struct MessagePersonEntity {
    static let defaultQuery = MessagePersonQuery()

    /// The Discord user ID.
    let id: String
    var person: IntentPerson

    let name: String
    let avatarURL: URL?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: avatarURL.map { .init(url: $0) })
    }

    init(_ user: User, nickname: String? = nil, isMe: Bool = false) {
        id = user.id.description
        name = nickname ?? user.displayName
        avatarURL = user.avatarURL
        person = IntentPerson(user, nickname: nickname, isMe: isMe)
    }
}

struct MessagePersonQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    @MainActor func entities(for identifiers: [String]) async throws -> [MessagePersonEntity] {
        // A server member who wrote a loaded message need not be a friend or have a DM.
        let people = Dictionary(
            (model.intentPeople() + model.retainedMessages.map(\.author)).map { ($0.id.description, $0) }, uniquingKeysWith: { first, _ in first }
        )
        return identifiers.compactMap { people[$0] }.map { MessagePersonEntity($0, nickname: model.friendNickname(for: $0.id)) }
    }

    @MainActor func entities(matching string: String) async throws -> [MessagePersonEntity] {
        model.intentPeople(matching: string).map { MessagePersonEntity($0, nickname: model.friendNickname(for: $0.id)) }
    }

    @MainActor func suggestedEntities() async throws -> [MessagePersonEntity] {
        model.intentPeople().map { MessagePersonEntity($0, nickname: model.friendNickname(for: $0.id)) }
    }
}

@AppEnum(schema: .messages.messageType)
enum MessageTypeOption: String {
    case unspecified

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.unspecified: "Message"]
}

@AppEnum(schema: .messages.messageAttribute)
enum MessageAttribute: String {
    case edited, pinned

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.edited: "Edited", .pinned: "Pinned"]
}

@AppEnum(schema: .messages.conversationAttribute)
enum ConversationAttribute: String {
    case muted

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.muted: "Muted"]
}

/// Discord has no message effects; the schema still needs the type.
@AppEnum(schema: .messages.messageEffect)
enum MessageEffect: String {
    case unspecified

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.unspecified: "None"]
}

@UnionValue
enum MessageReaction {
    case attributedString(AttributedString)
}

/// A file on a message, described rather than downloaded.
@AppEntity(schema: .messages.customAttachment)
struct MessageFileEntity {
    static let defaultQuery = MessageFileQuery()

    let id: String
    var sourceName: AttributedString?
    var description: AttributedString?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(description.map { String($0.characters) } ?? id)")
    }

    init(_ attachment: Attachment) {
        id = attachment.id
        sourceName = "Discord"
        description = AttributedString(attachment.filename)
    }
}

struct MessageFileQuery: EntityQuery {
    @Dependency private var model: AppModel

    @MainActor func entities(for identifiers: [String]) async throws -> [MessageFileEntity] {
        let wanted = Set(identifiers)
        return model.retainedMessages.flatMap(\.attachments).filter { wanted.contains($0.id) }.map { MessageFileEntity($0) }
    }
}

@AppEntity(schema: .messages.message)
struct MessageEntity {
    static let defaultQuery = MessageQuery()

    /// The channel and message IDs, since Discord looks a message up through its channel.
    let id: String
    var messageType: MessageTypeOption
    var author: MessagePersonEntity
    var isRead: Bool
    var attributes: Set<MessageAttribute>
    var conversation: ConversationEntity
    var date: Date
    var subject: AttributedString?
    var body: AttributedString?
    var attachments: [IntentFile]
    var audioMessage: IntentFile?
    var customAttachments: [MessageFileEntity]
    var locations: [GeoToolbox.PlaceDescriptor]
    var links: [LinkPresentation.LinkMetadata]
    var messageEffect: MessageEffect?
    var reaction: MessageReaction?
    var referencedMessage: MessageEntity?
    var notificationIdentifier: String?

    var displayRepresentation: DisplayRepresentation {
        let text = body.map { String($0.characters) } ?? customAttachments.compactMap(\.description).map { String($0.characters) }.joined(separator: ", ")
        return DisplayRepresentation(title: "\(text)", subtitle: "\(conversation.name)")
    }

    init(_ message: Message, author: MessagePersonEntity, conversation: ConversationEntity, isRead: Bool) {
        id = Self.id(channelID: message.channelID, messageID: message.id)
        messageType = .unspecified
        self.author = author
        self.isRead = isRead
        attributes = Set([message.editedTimestamp == nil ? nil : .edited, message.isPinned ? .pinned : nil].compactMap(\.self))
        self.conversation = conversation
        date = message.timestamp
        body = message.content.isEmpty ? nil : AttributedString(message.content)
        attachments = []
        customAttachments = message.attachments.map { MessageFileEntity($0) }
        locations = []
        links = []
    }

    var plainText: String { body.map { String($0.characters) } ?? "" }

    static func id(channelID: ChannelID, messageID: MessageID) -> String { "\(channelID)/\(messageID)" }

    static func parse(_ id: String) -> (channelID: ChannelID, messageID: MessageID)? {
        let parts = id.split(separator: "/")
        guard parts.count == 2, let channelID = ChannelID(String(parts[0])), let messageID = MessageID(String(parts[1])) else { return nil }
        return (channelID, messageID)
    }
}

struct MessageQuery: EntityStringQuery {
    @Dependency var model: AppModel

    @MainActor func entities(for identifiers: [String]) async throws -> [MessageEntity] {
        guard AppIntentsCapability.readMessages.isAllowed else { return [] }
        var entities: [MessageEntity] = []
        for identifier in identifiers {
            // One deleted message must not lose the others.
            guard let message = try? await model.intentMessage(identifier) else { continue }
            entities.append(contentsOf: model.intentEntities([message]))
        }
        return entities
    }

    /// Searches the messages the app has loaded.
    @MainActor func entities(matching string: String) async throws -> [MessageEntity] {
        guard AppIntentsCapability.readMessages.isAllowed else { return [] }
        return model.intentEntities(model.intentLoadedMessages().filter {
            $0.content.localizedStandardContains(string) || $0.author.displayName.localizedStandardContains(string)
        })
    }

    @MainActor func suggestedEntities() async throws -> [MessageEntity] {
        guard AppIntentsCapability.readMessages.isAllowed else { return [] }
        return model.intentEntities(Array(model.intentLoadedMessages().prefix(25)))
    }
}

/// Lets Siri carry a message or a person into another app, such as "add this to a note".
extension MessageEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.plainText)
    }
}

extension MessagePersonEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ValueRepresentation(exporting: \.person)
    }
}

extension IntentPerson {
    nonisolated init(_ user: User, nickname: String? = nil, isMe: Bool = false) {
        self.init(
            identifier: .applicationDefined(user.id.description),
            name: .displayName(nickname ?? user.displayName),
            handle: .init(applicationDefined: user.username),
            isMe: isMe
        )
    }
}

extension AppModel {
    /// Friends and the people in the account's DMs.
    func intentPeople() -> [User] {
        var seen: Set<UserID> = []
        let recipients = snapshot?.channels.filter(\.isListedDirectMessage).flatMap(\.recipients) ?? []
        return (relationships.filter { $0.type == .friend }.compactMap(\.user) + recipients).filter { seen.insert($0.id).inserted }
    }

    func intentPeople(matching text: String) -> [User] {
        let text = text.trimmingPrefix("@")
        return intentPeople().filter { user in
            [user.displayName, user.username, friendNickname(for: user.id)].contains { $0?.localizedStandardContains(text) == true }
        }
    }

    /// Newest first, without local sends Discord has not confirmed.
    func intentLoadedMessages() -> [Message] {
        var seen: Set<MessageID> = []
        return (messages + messageCache.values.flatMap(\.self))
            .filter { $0.outboxState == .confirmed && seen.insert($0.id).inserted }
            .sorted { $0.id > $1.id }
    }

    /// The loaded copy, or a fresh one from Discord when the message is not loaded.
    func intentMessage(_ entityID: String) async throws -> Message {
        guard let (channelID, messageID) = MessageEntity.parse(entityID) else { throw SakuraCordIntentError.messageUnavailable }
        if let message = retainedMessage(channelID: channelID, messageID: messageID) { return message }
        guard snapshot != nil else { throw SakuraCordIntentError.signedOut }
        let page = try await accountSession().provider.messages(in: channelID, anchoredAt: .around(messageID), limit: 5)
        guard let message = page.messages.first(where: { $0.id == messageID }) else { throw SakuraCordIntentError.messageUnavailable }
        return message
    }

    /// Leaves out messages in threads, which Siri has no conversation for.
    func intentEntities(_ messages: [Message]) -> [MessageEntity] {
        let channelIDs = Set(messages.map(\.channelID))
        let conversations = Dictionary(
            (snapshot?.channels ?? []).filter { channelIDs.contains($0.id) }.map { ($0.id, intentConversation(for: $0)) },
            uniquingKeysWith: { first, _ in first }
        )
        return messages.compactMap { message in
            conversations[message.channelID].map { conversation in
                MessageEntity(
                    message,
                    author: MessagePersonEntity(
                        message.author, nickname: friendNickname(for: message.author.id), isMe: message.author.id == currentUser?.id
                    ),
                    conversation: conversation,
                    isRead: conversation.isRead
                        || readState[message.channelID]?.lastAcknowledgedMessageID.map { $0 >= message.id } == true
                )
            }
        }
    }
}

extension SakuraCordIntentError {
    static let messageUnavailable = SakuraCordIntentError("That message is no longer available.")
}
