import DiscordProtocol
import SakuraCordPersistence

/// One account's provider and local storage, replaced together when the account changes.
public struct SakuraClient: Sendable {
    /// SakuraKit's own version, shown in About. Raise it by hand when the kit changes.
    public static let version = "1.0"

    public var provider: any ChatProvider
    public var database: SakuraCordDatabase?

    public init(provider: any ChatProvider, database: SakuraCordDatabase?) {
        self.provider = provider
        self.database = database
    }

    /// The client in place while no account is connected. Only offline testing
    /// may use fixtures; a normal launch gets a provider with no data.
    public static func disconnected(
        offline: Bool, provider: (any ChatProvider)? = nil
    ) -> SakuraClient {
        offline
            ? SakuraClient(provider: provider ?? MockChatProvider(), database: try? SakuraCordDatabase(inMemory: true))
            : SakuraClient(provider: provider ?? SignedOutChatProvider(), database: nil)
    }

    public var inbox: any InboxProviding { provider }
}
