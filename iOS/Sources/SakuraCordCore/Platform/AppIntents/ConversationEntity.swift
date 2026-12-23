import AppIntents
import SakuraCordModels

/// A DM, group DM, server channel, or a friend with no DM open yet, as Siri, Spotlight and Shortcuts see it.
@AppEntity(schema: .messages.conversation)
struct ConversationEntity {
    static let defaultQuery = ConversationQuery()

    /// A channel ID, or `user:` and the other person's user ID for a one-to-one DM, so a saved
    /// shortcut to a friend keeps working once their DM is opened.
    let id: String
    let name: String
    /// The server's name, "Direct Messages" or "Friends".
    let place: String
    /// Usernames and nicknames a spoken request may use instead of the display name.
    let aliases: [String]
    var recipients: [MessagePersonEntity]
    var displayName: String
    var previewText: AttributedString
    var conversationName: String?
    var isRead: Bool
    var attributes: Set<ConversationAttribute>
    var dateLastActive: Date?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(place)")
    }

    init(
        id: String, name: String, place: String, aliases: [String], recipients: [MessagePersonEntity],
        preview: String = "", isGroup: Bool = false, isRead: Bool = true, isMuted: Bool = false, lastActive: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.place = place
        self.aliases = aliases
        self.recipients = recipients
        displayName = name
        previewText = AttributedString(preview)
        conversationName = isGroup ? name : nil
        self.isRead = isRead
        attributes = isMuted ? [.muted] : []
        dateLastActive = lastActive
    }

    func matches(_ text: String) -> Bool {
        let text = text.trimmingPrefix("@")
        return ([name, place] + aliases).contains { $0.localizedStandardContains(text) }
    }
}

struct ConversationQuery: EntityStringQuery {
    @Dependency var model: AppModel

    func entities(for identifiers: [String]) async throws -> [ConversationEntity] {
        let wanted = Set(identifiers)
        return await model.intentConversations().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ConversationEntity] {
        await model.intentConversations().filter { $0.matches(string) }
    }

    func suggestedEntities() async throws -> [ConversationEntity] {
        // Every suggestion is spelled into each phrase that takes one, and an app gets 1,000 phrases in all.
        // The most recent come first; the rest are still found by name.
        Array(await model.intentConversations().prefix(100))
    }
}

struct SakuraCordIntentError: Error, CustomLocalizedStringResourceConvertible {
    let localizedStringResource: LocalizedStringResource

    init(_ message: LocalizedStringResource) {
        localizedStringResource = message
    }

    static let signedOut = SakuraCordIntentError("Sign in to SakuraCord first.")
    static let conversationUnavailable = SakuraCordIntentError("That conversation is no longer available.")
}

extension AppModel {
    private static let friendPrefix = "user:"

    /// Most recently active first, so Siri's suggestions start with the conversations in use; then friends without a DM.
    /// `includesActivity` is off for Spotlight, which would otherwise observe, and rebuild on, every new message.
    func intentConversations(includesActivity: Bool = true) -> [ConversationEntity] {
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
            .map { intentConversation(for: $0, guildNames: guildNames, includesActivity: includesActivity) }
        let friends = relationships
            .filter { $0.type == .friend && !directMessageUserIDs.contains($0.id) }
            .compactMap(\.user)
            .map(intentConversation(with:))
        return conversations + friends
    }

    /// A person with no DM open yet; `intentChannel` finds or opens it.
    func intentConversation(with user: User) -> ConversationEntity {
        let nickname = friendNickname(for: user.id)
        return ConversationEntity(
            id: Self.friendPrefix + user.id.description,
            name: nickname ?? user.displayName,
            place: String(localized: "Friends"),
            aliases: [user.username, user.displayName],
            recipients: [MessagePersonEntity(user, nickname: nickname)]
        )
    }

    func intentConversation(for channel: Channel) -> ConversationEntity {
        let guildNames = snapshot?.guilds.first { $0.id == channel.guildID }.map { [$0.id: $0.name] } ?? [:]
        return intentConversation(for: channel, guildNames: guildNames, includesActivity: true)
    }

    private func intentConversation(for channel: Channel, guildNames: [GuildID: String], includesActivity: Bool) -> ConversationEntity {
        // Siri may show the preview without asking, so it follows the switch for reading messages.
        let showsPreview = includesActivity && AppIntentsCapability.readMessages.isAllowed
        let latest = showsPreview ? (channel.id == selectedChannelID ? messages.last : messageCache[channel.id]?.last) : nil
        return ConversationEntity(
            id: Self.intentID(for: channel),
            name: channel.name,
            place: channel.guildID.flatMap { guildNames[$0] } ?? String(localized: "Direct Messages"),
            aliases: channel.recipients.flatMap { [$0.username] + [friendNickname(for: $0.id)].compactMap(\.self) },
            recipients: channel.recipients.map { MessagePersonEntity($0, nickname: friendNickname(for: $0.id)) },
            preview: latest?.content ?? "",
            isGroup: channel.kind == .groupDirectMessage,
            isRead: !includesActivity || !readState.unread(channelID: channel.id),
            isMuted: includesActivity && isChannelMuted(channel),
            lastActive: channel.lastActivityDate
        )
    }

    static func intentID(for channel: Channel) -> String {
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
