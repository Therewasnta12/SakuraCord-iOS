import MediaPlayer
import SakuraCordModels
import UIKit

/// Shares the song playing in Apple Music as a "Listening to Apple Music" status.
/// iOS lets apps read only the system music player, so other services can't be shared.
@MainActor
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

    private var lastShared: ProfileActivity?

    private func refresh() {
        guard let model else { return }
        let activity = UserDefaults.standard.bool(forKey: Self.enabledKey)
            && MPMediaLibrary.authorizationStatus() == .authorized ? currentSong() : nil
        guard activity != lastShared else { return }
        lastShared = activity
        Task { await model.provider.setSharedActivity(activity) }
    }

    private func currentSong() -> ProfileActivity? {
        guard player.playbackState == .playing, let item = player.nowPlayingItem, let title = item.title else { return nil }
        var start = Date.now.addingTimeInterval(-player.currentPlaybackTime)
        // Recomputed from the clock, so it drifts by milliseconds; a new value each refresh sent a presence update for the same song.
        if let shared = lastShared?.start, abs(shared.timeIntervalSince(start)) < 2 { start = shared }
        return ProfileActivity(
            type: 2, name: "Apple Music", details: title, state: item.artist, imageText: item.albumTitle,
            imageURL: nil, start: start,
            end: item.playbackDuration > 0 ? start.addingTimeInterval(item.playbackDuration) : nil
        )
    }
}
