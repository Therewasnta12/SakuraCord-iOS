import MediaPlayer
import Observation
import SakuraCordModels
import UIKit

/// Shares the song playing in Apple Music as a "Listening to Apple Music" status.
/// iOS lets apps read only the system music player, so other services can't be shared.
@MainActor @Observable
final class AppleMusicPresence {
    static let shared = AppleMusicPresence()
    static let enabledKey = "dev.sakuracord.share-apple-music"

    private var model: AppModel?
    private var tokens: [NSObjectProtocol] = []
    private let player = MPMusicPlayerController.systemMusicPlayer

    private init() {}

    func start(model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        player.beginGeneratingPlaybackNotifications()
        let center = NotificationCenter.default
        for name in [Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
                     .MPMusicPlayerControllerPlaybackStateDidChange,
                     UIApplication.didBecomeActiveNotification,
                     UserDefaults.didChangeNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AppleMusicPresence.shared.refresh() }
            })
        }
        refresh()
    }

    private(set) var lastShared: ProfileActivity?
    /// The playing song's catalog artwork and page, looked up once per song.
    private var catalog: (songID: MPMediaEntityPersistentID, artwork: URL?, page: URL?)?

    /// Discord doesn't reliably send your own activity back, so your profile adds the song being shared.
    func addingSharedSong(to activities: [ProfileActivity]) -> [ProfileActivity] {
        guard let lastShared, !activities.contains(where: { $0.type == 2 }) else { return activities }
        return activities + [lastShared]
    }

    private func refresh() {
        guard let model else { return }
        let activity = UserDefaults.standard.bool(forKey: Self.enabledKey)
            && MPMediaLibrary.authorizationStatus() == .authorized ? currentSong() : nil
        guard activity != lastShared else { return }
        lastShared = activity
        Task { await model.provider.setSharedActivity(activity) }
    }

    // Apple Music app ID, icon and iTunes artwork lookup ported from
    // DinanathDash/SakuraCord feat/rich-presence-rpc (GPL-3.0).
    private static let applicationID = "1247654840780460125"
    private static let iconURL = URL(string: "https://cdn.discordapp.com/app-icons/1247654840780460125/393590f736eaf7d08120700c39b259d7.png")

    private func currentSong() -> ProfileActivity? {
        guard player.playbackState == .playing, let item = player.nowPlayingItem, let title = item.title else { return nil }
        let found = catalog?.songID == item.persistentID ? catalog : nil
        if found == nil { lookUpCatalog(for: item) }
        var start = Date.now.addingTimeInterval(-player.currentPlaybackTime)
        // Recomputed from the clock, so it drifts by milliseconds; a new value each refresh sent a presence update for the same song.
        if let shared = lastShared?.start, abs(shared.timeIntervalSince(start)) < 2 { start = shared }
        return ProfileActivity(
            type: 2, name: "Apple Music", details: title, state: item.artist, imageText: item.albumTitle,
            imageURL: found?.artwork ?? Self.iconURL, start: start,
            end: item.playbackDuration > 0 ? start.addingTimeInterval(item.playbackDuration) : nil,
            url: found?.page, applicationID: Self.applicationID
        )
    }

    /// Finds the song in the iTunes catalog, by store ID when it has one, then shares again.
    private func lookUpCatalog(for item: MPMediaItem) {
        let songID = item.persistentID
        catalog = (songID, nil, nil)
        var search = URLComponents(string: "https://itunes.apple.com/search")
        search?.queryItems = [
            URLQueryItem(name: "term", value: [item.title, item.artist].compactMap(\.self).joined(separator: " ")),
            URLQueryItem(name: "media", value: "music"), URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        var lookup = URLComponents(string: "https://itunes.apple.com/lookup")
        lookup?.queryItems = [URLQueryItem(name: "id", value: item.playbackStoreID)]
        let queries = [item.playbackStoreID.isEmpty ? nil : lookup?.url, search?.url].compactMap(\.self)
        Task {
            for query in queries {
                guard let (data, _) = try? await URLSession.shared.data(from: query),
                      let result = try? JSONDecoder().decode(CatalogResults.self, from: data).results.first else { continue }
                guard catalog?.songID == songID else { return }
                catalog = (
                    songID,
                    result.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb")) },
                    result.trackViewUrl.flatMap(URL.init)
                )
                refresh()
                return
            }
        }
    }

    private struct CatalogResults: Decodable {
        struct Song: Decodable {
            var artworkUrl100: String?
            var trackViewUrl: String?
        }

        var results: [Song]
    }
}
