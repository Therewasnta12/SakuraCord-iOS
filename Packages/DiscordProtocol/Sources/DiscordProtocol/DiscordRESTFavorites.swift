import Foundation
import SakuraCordModels

extension DiscordRESTProvider {
    /// Reads Discord's Favorites out of a full or partial PreloadedUserSettings.
    func applyFavoritesProto(_ preloaded: Data, replacesAllSettings: Bool) {
        guard let favorites = DiscordSettingsProto.favoritesSettings(in: preloaded) ?? (replacesAllSettings ? Data() : nil)
        else { return }
        favoritesSettings = favorites
        continuation?.yield(.favoriteChannelsChanged(DiscordSettingsProto.favoriteChannels(from: favorites)))
    }

    public func setChannelFavorite(_ channelID: ChannelID, isFavorite: Bool) async throws {
        let favorites = DiscordSettingsProto.updatingFavorite(channelID, isFavorite: isFavorite, in: favoritesSettings ?? Data())
        let response: UserSettingsProtoDTO = try await request(
            "/users/@me/settings-proto/1",
            method: "PATCH",
            body: ["settings": .string(DiscordSettingsProto.protoLengthDelimitedField(15, favorites).base64EncodedString())]
        )
        applyGuildSettingsProto(response.settings)
    }
}
