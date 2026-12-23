import AppIntents
import CoreSpotlight
import UIKit

/// Spotlight lists conversations, and Siri uses the index as context for requests that name one.
extension ConversationEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.keywords = aliases + [place]
        return attributes
    }
}

/// What a Spotlight result or "Open Alex in SakuraCord" runs.
@AppIntent(schema: .system.open)
struct OpenConversationIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Conversation"
    static let description = IntentDescription("Opens a DM, channel or friend in SakuraCord.")

    var target: ConversationEntity
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        model.navigate(to: try await model.intentChannel(target).id)
        return .result()
    }
}

/// "Search SakuraCord for pizza": runs the app's own search, which reaches messages the app has not loaded.
@AppIntent(schema: .system.searchInApp)
struct SearchMessagesIntent: ShowInAppSearchResultsIntent {
    static let title: LocalizedStringResource = "Search Messages"
    static let description = IntentDescription("Searches the server you have open, or all your DMs, and shows the results.")
    static let searchScopes: [StringSearchScope] = [.general]

    var criteria: StringSearchCriteria
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        try AppIntentsCapability.readMessages.check()
        guard model.snapshot != nil else { throw SakuraCordIntentError.signedOut }
        guard model.canShowMessageSearch, model.selectedChannelID != nil else {
            throw SakuraCordIntentError("Open a DM or channel first, then search.")
        }
        model.messageSearch.tokens = []
        model.messageSearch.queryText = criteria.term
        model.submitMessageSearchInput()
        return .result()
    }
}

/// Keeps Spotlight's copy of the conversations in step with the account, or empty while its switch is off.
enum ConversationSpotlightIndex {
    private static var indexed: Set<[String]> = []

    /// Leaving the app comes before any search in Spotlight. Following every change instead rebuilt the whole list
    /// on the main actor for each new message.
    static func start(model: AppModel) {
        Task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.willResignActiveNotification).map({ _ in }) {
                await update(model.intentConversations(includesActivity: false))
            }
        }
    }

    /// Order changes with every new message, so only a different set of conversations is written.
    static func update(_ conversations: [ConversationEntity], rebuilds: Bool = false) async {
        let wanted = AppIntentsCapability.spotlight.isAllowed ? conversations : []
        let keys = Set(wanted.map { [$0.id, $0.name, $0.place] + $0.aliases })
        guard rebuilds || keys != indexed else { return }
        indexed = keys
        // Spotlight is best effort: a failed write is replaced by the next change.
        try? await CSSearchableIndex.default().deleteAppEntities(ofType: ConversationEntity.self)
        if !wanted.isEmpty { try? await CSSearchableIndex.default().indexAppEntities(wanted) }
    }
}

extension ConversationQuery: IndexedEntityQuery {
    func reindexEntities(for identifiers: [String], indexDescription: CSSearchableIndexDescription) async throws {
        try await reindexAllEntities(indexDescription: indexDescription)
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        await ConversationSpotlightIndex.update(await model.intentConversations(includesActivity: false), rebuilds: true)
    }
}
