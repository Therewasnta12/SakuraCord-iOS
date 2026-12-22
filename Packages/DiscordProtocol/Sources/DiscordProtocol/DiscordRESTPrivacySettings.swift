import Foundation
import SakuraCordModels

public protocol AccountPrivacySettingsProviding: Sendable {
    /// Nil until the account's settings have loaded.
    func accountPrivacySettings() async -> AccountPrivacySettings?
    func updateSharesActivity(_ shares: Bool) async throws
    func updateDirectMessageSpamFilter(_ filter: DirectMessageSpamFilter) async throws
}

extension DiscordRESTProvider: AccountPrivacySettingsProviding {
    public func accountPrivacySettings() async -> AccountPrivacySettings? {
        guard let root = inboxSettingsProto, let status = profileStatusSettings else { return nil }
        return AccountPrivacySettings(
            sharesActivity: DiscordSettingsProto.showsCurrentGame(in: status),
            spamFilter: DiscordSettingsProto.spamFilter(in: root)
        )
    }

    public func updateSharesActivity(_ shares: Bool) async throws {
        guard profileStatusSettings != nil else {
            throw ChatProviderError.invalidRequest("Wait for your account settings to finish loading.")
        }
        _ = try await saveStatusSettings(userInitiated: true) {
            DiscordSettingsProto.updatingShowsCurrentGame(shares, in: $0)
        }
    }

    public func updateDirectMessageSpamFilter(_ filter: DirectMessageSpamFilter) async throws {
        try await saveRootSettings { DiscordSettingsProto.updatingSpamFilter(filter, in: $0) }
    }
}

extension DiscordSettingsProto {
    /// StatusSettings.show_current_game (3) is a BoolValue that defaults to true.
    static func showsCurrentGame(in statusSettings: Data) -> Bool {
        guard let wrapper = lastField(3, in: statusSettings)?.payload else { return true }
        return lastField(1, in: wrapper)?.varint == 1
    }

    /// PreloadedUserSettings.text_and_images (6), dm_spam_filter_v2 (27).
    /// Unset means non-friends.
    static func spamFilter(in root: Data) -> DirectMessageSpamFilter {
        let textAndImages = lastField(6, in: root)?.payload ?? Data()
        return lastField(27, in: textAndImages)?.varint
            .flatMap { DirectMessageSpamFilter(rawValue: Int(clamping: $0)) } ?? .nonFriends
    }

    /// settings-proto/1 replaces the complete TextAndImagesSettings message, so
    /// every other field in it is retained byte for byte.
    static func updatingSpamFilter(_ filter: DirectMessageSpamFilter, in root: Data) -> Data {
        var reader = ProtoReader(data: lastField(6, in: root)?.payload ?? Data())
        var textAndImages = Data()
        while let field = reader.readRawField() {
            if field.field != 27 { textAndImages.append(field.raw) }
        }
        textAndImages.append(protoVarintField(27, UInt64(filter.rawValue)))
        return protoLengthDelimitedField(6, textAndImages)
    }

    private static func lastField(_ number: Int, in data: Data) -> RawProtoField? {
        var reader = ProtoReader(data: data)
        var result: RawProtoField?
        while let field = reader.readRawField() {
            if field.field == number { result = field }
        }
        return result
    }
}
