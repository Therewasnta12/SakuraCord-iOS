import DiscordProtocol
import Foundation
import SakuraCordModels
import SakuraCordPersistence

/// Creates the providers and databases that make up an account's client.
public struct SakuraClientFactory {
    public typealias StoredProvider = (CredentialHandle, String?) -> any ChatProvider
    public typealias PendingProvider = (PendingDiscordCredential, String?) -> any PendingCredentialChatProvider
    public typealias AccountDatabase = (AccountID) -> SakuraCordDatabase?

    private let storedProvider: StoredProvider
    private let pendingProvider: PendingProvider
    private let accountDatabase: AccountDatabase

    /// The closures replace live providers and on-disk storage in tests.
    public init(
        credentialStore: any CredentialStore,
        anonymisesUploadFilenames: @escaping @Sendable () async -> Bool,
        prepareUploadFile: @escaping @Sendable (URL) async throws -> PreparedUploadFile,
        storedProvider: StoredProvider? = nil,
        pendingProvider: PendingProvider? = nil,
        accountDatabase: AccountDatabase? = nil
    ) {
        self.storedProvider = storedProvider ?? { handle, installationID in
            DiscordRESTProvider(
                credentials: credentialStore, handle: handle, installationID: installationID,
                anonymisesUploadFilenames: anonymisesUploadFilenames, prepareUploadFile: prepareUploadFile
            )
        }
        self.pendingProvider = pendingProvider ?? { credential, installationID in
            DiscordRESTProvider(
                pendingCredential: credential, installationID: installationID,
                anonymisesUploadFilenames: anonymisesUploadFilenames, prepareUploadFile: prepareUploadFile
            )
        }
        self.accountDatabase = accountDatabase ?? { try? SakuraCordDatabase(accountID: $0) }
    }

    public static func credentialStore(offline: Bool, usesInsecureDebugCredentials: Bool) -> any CredentialStore {
        if offline { return OfflineCredentialStore() }
        if usesInsecureDebugCredentials { return InsecureDebugMigratingCredentialStore() }
        return KeychainCredentialStore()
    }

    public func provider(for handle: CredentialHandle, installationID: String?) -> any ChatProvider {
        storedProvider(handle, installationID)
    }

    public func provider(
        for credential: PendingDiscordCredential, installationID: String?
    ) -> any PendingCredentialChatProvider {
        pendingProvider(credential, installationID)
    }

    public func database(for accountID: AccountID) -> SakuraCordDatabase? {
        accountDatabase(accountID)
    }
}
