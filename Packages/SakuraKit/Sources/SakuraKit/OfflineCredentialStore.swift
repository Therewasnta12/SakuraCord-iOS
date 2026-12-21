import DiscordProtocol
import Foundation

actor OfflineCredentialStore: CredentialStore {
    func store(_ credential: Data, accountID: String) async throws -> CredentialHandle {
        throw ChatProviderError.invalidRequest(
            "Credential storage is unavailable in offline testing mode.")
    }

    func credential(for handle: CredentialHandle) async throws -> Data {
        throw ChatProviderError.invalidRequest(
            "Credentials are unavailable in offline testing mode.")
    }

    func remove(_ handle: CredentialHandle) async throws {}

    func handles() async throws -> [CredentialHandle] {
        []
    }
}
