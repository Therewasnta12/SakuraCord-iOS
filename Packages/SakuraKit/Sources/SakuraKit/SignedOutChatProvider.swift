import DiscordProtocol
import Foundation
import SakuraCordModels

/// A network-free provider used only while the normal app is signed out.
/// It intentionally contains no fixtures, so normal launches cannot fall
/// through to the offline testing experience.
public actor SignedOutChatProvider: ChatProvider {
    public init() {}

    public func bootstrap() async throws -> BootstrapSnapshot {
        throw ChatProviderError.unauthenticated
    }

    public func channels(in guildID: GuildID?) async throws -> [Channel] {
        throw ChatProviderError.unauthenticated
    }

    public func members(in guildID: GuildID?) async throws -> [Member] {
        throw ChatProviderError.unauthenticated
    }

    public func profile(for userID: UserID, in guildID: GuildID?) async throws -> UserProfile {
        throw ChatProviderError.unauthenticated
    }

    public func currentStatus() async -> PresenceStatus {
        .offline
    }

    public func updateStatus(_ status: PresenceStatus) async throws {
        throw ChatProviderError.unauthenticated
    }

    public func messages(in channelID: ChannelID, before: MessageID?, limit: Int) async throws -> MessagePage {
        throw ChatProviderError.unauthenticated
    }

    public func send(_ draft: SendMessageDraft) async throws -> Message {
        throw ChatProviderError.unauthenticated
    }

    public func edit(_ message: Message, content: String) async throws -> Message {
        throw ChatProviderError.unauthenticated
    }

    public func delete(messageID: MessageID, channelID: ChannelID) async throws {
        throw ChatProviderError.unauthenticated
    }

    public func toggleReaction(_ emoji: String, messageID: MessageID, channelID: ChannelID) async throws {
        throw ChatProviderError.unauthenticated
    }

    public func eventStream() async -> AsyncStream<ClientEvent> {
        AsyncStream { $0.finish() }
    }

    public func disconnect() async {}
}
