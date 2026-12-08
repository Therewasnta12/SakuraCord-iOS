import AppIntents
import SakuraCordModels

/// A DM, group DM, server channel, or a friend with no DM open yet, as Siri, Spotlight and Shortcuts see it.
struct ConversationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Conversation"
    static let defaultQuery = ConversationQuery()

    /// A channel ID, or `user:` and the other person's user ID for a one-to-one DM, so a saved
    /// shortcut to a friend keeps working once their DM is opened.
    let id: String
    let name: String
    /// The server's name, "Direct Messages" or "Friends".
    let place: String
    /// Usernames and nicknames a spoken request may use instead of the display name.
    let aliases: [String]

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(place)")
    }

    func matches(_ text: String) -> Bool {
        let text = text.trimmingPrefix("@")
        return ([name, place] + aliases).contains { $0.localizedStandardContains(text) }
    }
}

struct ConversationQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    func entities(for identifiers: [String]) async throws -> [ConversationEntity] {
        let wanted = Set(identifiers)
        return await model.intentConversations().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ConversationEntity] {
        await model.intentConversations().filter { $0.matches(string) }
    }

    func suggestedEntities() async throws -> [ConversationEntity] {
        await model.intentConversations()
    }
}

struct SakuraCordIntentError: Error, CustomLocalizedStringResourceConvertible {
    let localizedStringResource: LocalizedStringResource

    init(_ message: LocalizedStringResource) {
        localizedStringResource = message
    }

    static let signedOut = SakuraCordIntentError("Sign in to SakuraCord first.")
    static let conversationUnavailable = SakuraCordIntentError("That conversation is no longer available.")
    static let readingMessagesOff = SakuraCordIntentError("Turn on Read Messages in SakuraCord’s Siri & Shortcuts settings first.")
}

extension AppModel {
    private static let friendPrefix = "user:"

    /// Most recently active first, so Siri's suggestions start with the conversations in use; then friends without a DM.
    func intentConversations() -> [ConversationEntity] {
        guard let snapshot else { return [] }
        let guildNames = Dictionary(snapshot.guilds.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let channels = snapshot.channels.filter { channel in
            switch channel.kind {
            case .directMessage, .groupDirectMessage: channel.isListedDirectMessage
            case .text, .announcement, .voice: channel.guildID != nil
            case .forum, .unknown: false
            }
        }
        let directMessageUserIDs = Set(channels.filter { $0.kind == .directMessage }.flatMap { $0.recipients.map(\.id) })
        let conversations = channels
            .sorted { $0.lastActivityDate > $1.lastActivityDate }
            .map { channel in
                ConversationEntity(
                    id: Self.intentID(for: channel),
                    name: channel.name,
                    place: channel.guildID.flatMap { guildNames[$0] } ?? String(localized: "Direct Messages"),
                    aliases: channel.recipients.flatMap { [$0.username] + [friendNickname(for: $0.id)].compactMap(\.self) }
                )
            }
        let friends = relationships
            .filter { $0.type == .friend && !directMessageUserIDs.contains($0.id) }
            .compactMap { relationship in
                relationship.user.map { user in
                    ConversationEntity(
                        id: Self.friendPrefix + user.id.description,
                        name: relationship.nickname ?? user.displayName,
                        place: String(localized: "Friends"),
                        aliases: [user.username, user.displayName]
                    )
                }
            }
        return conversations + friends
    }

    private static func intentID(for channel: Channel) -> String {
        guard channel.kind == .directMessage, channel.recipients.count == 1, let user = channel.recipients.first else {
            return channel.id.description
        }
        return friendPrefix + user.id.description
    }

    /// Opens the DM with a friend who has none only when `opensDirectMessage`; reading needs no new DM.
    func intentChannel(_ conversation: ConversationEntity, opensDirectMessage: Bool = true) async throws -> Channel {
        guard let snapshot else { throw SakuraCordIntentError.signedOut }
        if let channel = snapshot.channels.first(where: { $0.id.description == conversation.id }) { return channel }
        guard conversation.id.hasPrefix(Self.friendPrefix),
              let userID = UserID(String(conversation.id.dropFirst(Self.friendPrefix.count)))
        else { throw SakuraCordIntentError.conversationUnavailable }
        if let channel = snapshot.channels.first(where: { $0.kind == .directMessage && $0.recipients.map(\.id) == [userID] }) {
            return channel
        }
        guard opensDirectMessage else { throw SakuraCordIntentError("You have no messages with \(conversation.name) yet.") }
        let channel = try await accountSession().provider.ensurePrivateChannel(for: userID)
        if self.snapshot?.channels.contains(where: { $0.id == channel.id }) == false {
            self.snapshot?.channels.append(channel)
            forwardSearchSourceRevision &+= 1
        }
        return channel
    }
}
