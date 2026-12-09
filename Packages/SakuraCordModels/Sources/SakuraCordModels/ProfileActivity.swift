import Foundation

/// A presence activity other than a custom status, as Discord's profile cards draw it:
/// a game, stream, song, show or competition.
public struct ProfileActivity: Codable, Hashable, Sendable {
    /// Discord's activity type: 0 playing, 1 streaming, 2 listening, 3 watching, 5 competing.
    public var type: Int
    public var name: String
    public var details: String?
    public var state: String?
    /// The large image's caption, which music services use for the album.
    public var imageText: String?
    public var imageURL: URL?
    public var start: Date?
    public var end: Date?

    public init(type: Int, name: String, details: String?, state: String?, imageText: String?, imageURL: URL?, start: Date?, end: Date?) {
        self.type = type
        self.name = name
        self.details = details
        self.state = state
        self.imageText = imageText
        self.imageURL = imageURL
        self.start = start
        self.end = end
    }

    public var heading: String {
        switch type {
        case 1: "Streaming \(name)"
        case 2: "Listening to \(name)"
        case 3: "Watching \(name)"
        case 5: "Competing in \(name)"
        default: "Playing"
        }
    }
}
