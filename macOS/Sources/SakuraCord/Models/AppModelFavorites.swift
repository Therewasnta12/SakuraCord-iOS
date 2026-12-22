import SakuraCordModels

extension AppModel {
    func isFavorite(_ channel: Channel) -> Bool {
        favoriteChannels.contains { $0.id == channel.id }
    }

    /// Favorited channels this account can see, each with the name Favorites shows for it.
    var favoriteChannelRows: [(channel: Channel, title: String)] {
        favoriteChannels.compactMap { favorite in
            guard !favorite.isCategory, !hiddenChannelIDs.contains(favorite.id), let channel = snapshot?.channels.first(where: { $0.id == favorite.id }) else { return nil }
            return (channel, favorite.nickname.isEmpty ? channel.name : favorite.nickname)
        }
    }

    func selectFavorites() {
        selectGuild(nil)
        showsFavorites = true
    }

    /// Adds or removes a channel in Discord's Favorites. Shown at once; Discord's reply confirms it.
    func toggleFavorite(_ channel: Channel) {
        let previous = favoriteChannels
        let isFavorite = !isFavorite(channel)
        if isFavorite {
            favoriteChannels.append(FavoriteChannel(id: channel.id, position: (favoriteChannels.map(\.position).max() ?? 0) + 1))
        } else {
            favoriteChannels.removeAll { $0.id == channel.id }
        }
        let session = accountSession()
        Task { [weak self] in
            do {
                try await session.provider.setChannelFavorite(channel.id, isFavorite: isFavorite)
            } catch is CancellationError {
            } catch {
                guard let self, self.isCurrentAccountSession(session) else { return }
                self.favoriteChannels = previous
                self.errorMessage = "Discord did not accept the change to Favorites."
            }
        }
    }
}
