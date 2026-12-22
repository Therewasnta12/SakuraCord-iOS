import AppIntents
import CoreSpotlight
import SakuraCordModels
import UIKit

/// Lets Siri find a message from a vague description, such as "what did Alex say about dinner".
extension MessageEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.textContent = body.map { String($0.characters) }
        attributes.authorNames = [author.name]
        attributes.contentCreationDate = date
        attributes.keywords = customAttachments.compactMap(\.description).map { String($0.characters) }
        return attributes
    }
}

/// What a message in Spotlight, or "show me that message", runs.
@AppIntent(schema: .system.open)
struct OpenMessageIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Message"
    static let description = IntentDescription("Opens a conversation at a message.")

    var target: MessageEntity
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        let message = try await model.intentMessage(target.id)
        let guildID = model.snapshot?.channels.first { $0.id == message.channelID }?.guildID
        model.navigate(to: guildID, channelID: message.channelID, messageID: message.id)
        return .result()
    }
}

/// Mirrors the messages the app has loaded, and nothing else: a message that is deleted, or belongs to an account
/// that signed out, leaves with the next update. Empty while its switch is off.
enum MessageSpotlightIndex {
    /// Made anew each time, since the class is not Sendable; the name is what identifies the index.
    nonisolated private static var index: CSSearchableIndex { CSSearchableIndex(name: "dev.sakuracord.messages") }
    /// The text last written for each message, or nil until this launch has replaced the previous one's index.
    private static var indexed: [String: String]?
    private static var updating: Task<Void, Never>?

    /// Leaving the app comes before any search in Spotlight, so nothing is written while someone is chatting.
    static func start(model: AppModel) {
        Task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.willResignActiveNotification).map({ _ in }) {
                await update(model: model)
            }
        }
    }

    /// One at a time, so a slow write can't land after the clear that follows it.
    static func update(model: AppModel, rebuilds: Bool = false) async {
        let previous = updating
        let task = Task {
            await previous?.value
            if rebuilds { indexed = nil }
            await write(model: model)
        }
        updating = task
        await task.value
    }

    private static func write(model: AppModel) async {
        let allowed = AppIntentsCapability.indexMessages.isAllowed && AppIntentsCapability.readMessages.isAllowed
        let messages = allowed ? model.intentLoadedMessages().filter { !model.isMessageSuppressed($0) } : []
        let entities = model.intentEntities(messages)
        let wanted = Dictionary(entities.map { ($0.id, $0.plainText) }, uniquingKeysWith: { first, _ in first })
        do {
            if let indexed {
                let removed = indexed.keys.filter { wanted[$0] == nil }
                if !removed.isEmpty { try await index.deleteAppEntities(identifiedBy: removed, ofType: MessageEntity.self) }
            } else {
                try await index.deleteAppEntities(ofType: MessageEntity.self)
            }
            let changed = entities.filter { indexed?[$0.id] != wanted[$0.id] }
            if !changed.isEmpty { try await index.indexAppEntities(changed) }
            indexed = wanted
        } catch {
            // Unknown state: the next update clears and rewrites everything.
            indexed = nil
        }
    }
}

extension MessageQuery: IndexedEntityQuery {
    func reindexEntities(for identifiers: [String], indexDescription: CSSearchableIndexDescription) async throws {
        await MessageSpotlightIndex.update(model: model, rebuilds: true)
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        await MessageSpotlightIndex.update(model: model, rebuilds: true)
    }
}
