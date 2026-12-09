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
        // The PATCH replaces all of Favorites, so editing before they load would erase the rest.
        guard let current = favoritesSettings else {
            throw ChatProviderError.invalidRequest("Favorites haven't loaded yet.")
        }
        let favorites = DiscordSettingsProto.updatingFavorite(channelID, isFavorite: isFavorite, in: current)
        // Kept before the request so a second toggle during it builds on this one.
        favoritesSettings = favorites
        let response: UserSettingsProtoDTO
        do {
            response = try await request(
                "/users/@me/settings-proto/1",
                method: "PATCH",
                body: ["settings": .string(DiscordSettingsProto.protoLengthDelimitedField(15, favorites).base64EncodedString())]
            )
        } catch {
            if favoritesSettings == favorites { favoritesSettings = current }
            throw error
        }
        applyGuildSettingsProto(response.settings)
    }
}
