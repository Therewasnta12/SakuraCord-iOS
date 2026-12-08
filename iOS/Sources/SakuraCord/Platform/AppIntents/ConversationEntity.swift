import AppIntents
import SakuraCordModels

/// A DM, group DM or server channel, as Siri, Spotlight and Shortcuts see it.
struct ConversationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Conversation"
    static let defaultQuery = ConversationQuery()

    let id: String
    let name: String
    /// The server's name, or "Direct Messages".
    let place: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(place)")
    }
}

struct ConversationQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    func entities(for identifiers: [String]) async throws -> [ConversationEntity] {
        let wanted = Set(identifiers)
        return await model.intentConversations().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ConversationEntity] {
        await model.intentConversations().filter {
            $0.name.localizedStandardContains(string) || $0.place.localizedStandardContains(string)
        }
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
}

extension AppModel {
    /// Most recently active first, so Siri's suggestions start with the conversations in use.
    func intentConversations() -> [ConversationEntity] {
        guard let snapshot else { return [] }
        let guildNames = Dictionary(uniqueKeysWithValues: snapshot.guilds.map { ($0.id, $0.name) })
        return snapshot.channels
            .filter { channel in
                switch channel.kind {
                case .directMessage, .groupDirectMessage: channel.isListedDirectMessage
                case .text, .announcement, .voice: channel.guildID != nil
                case .forum, .unknown: false
                }
            }
            .sorted { $0.lastActivityDate > $1.lastActivityDate }
            .map { channel in
                ConversationEntity(
                    id: channel.id.description,
                    name: channel.name,
                    place: channel.guildID.flatMap { guildNames[$0] } ?? String(localized: "Direct Messages")
                )
            }
    }

    func intentChannel(_ conversation: ConversationEntity) throws -> Channel {
        guard let snapshot else { throw SakuraCordIntentError.signedOut }
        guard let channel = snapshot.channels.first(where: { $0.id.description == conversation.id }) else {
            throw SakuraCordIntentError.conversationUnavailable
        }
        return channel
    }
}
