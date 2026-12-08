import AppIntents
import CoreSpotlight

/// Spotlight lists conversations, and Siri uses the index as context for requests that name one.
extension ConversationEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.keywords = aliases + [place]
        return attributes
    }
}

/// What a Spotlight result or "Open Alex in SakuraCord" runs.
struct OpenConversationIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Conversation"
    static let description = IntentDescription("Opens a DM, channel or friend in SakuraCord.")

    @Parameter(title: "Conversation") var target: ConversationEntity
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        model.navigate(to: try await model.intentChannel(target).id)
        return .result()
    }
}

/// Keeps Spotlight's copy of the conversations in step with the account, or empty while its switch is off.
enum ConversationSpotlightIndex {
    private static var indexed: Set<ConversationEntity> = []

    static func start(model: AppModel) {
        Task {
            for await conversations in Observations({ @MainActor in model.intentConversations() }) {
                await update(conversations)
            }
        }
    }

    /// Order changes with every new message, so only a different set of conversations is written.
    static func update(_ conversations: [ConversationEntity]) async {
        let wanted = AppIntentsCapability.spotlight.isAllowed ? Set(conversations) : []
        guard wanted != indexed else { return }
        indexed = wanted
        // Spotlight is best effort: a failed write is replaced by the next change.
        try? await CSSearchableIndex.default().deleteAppEntities(ofType: ConversationEntity.self)
        if !wanted.isEmpty { try? await CSSearchableIndex.default().indexAppEntities(Array(wanted)) }
    }
}
