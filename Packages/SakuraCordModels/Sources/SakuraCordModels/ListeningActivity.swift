import Foundation

/// A Spotify or Apple Music "Listening to" presence, as Discord's profile card draws it.
public struct ListeningActivity: Codable, Hashable, Sendable {
    public var service: String
    public var title: String
    public var artist: String?
    public var album: String?
    public var artworkURL: URL?
    public var start: Date?
    public var end: Date?

    public init(service: String, title: String, artist: String?, album: String?, artworkURL: URL?, start: Date?, end: Date?) {
        self.service = service
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.start = start
        self.end = end
    }

    public static let services: Set<String> = ["Spotify", "Apple Music"]
}
