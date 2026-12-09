/// A channel in Discord's Favorites, which syncs with the account across its clients.
public struct FavoriteChannel: Identifiable, Hashable, Sendable {
    public var id: ChannelID
    /// The name the user gave it in Favorites; empty keeps the channel's own.
    public var nickname: String
    public var position: Int
    /// A category made inside Favorites, which holds favorites rather than being a channel.
    public var isCategory: Bool

    public init(id: ChannelID, nickname: String = "", position: Int = 0, isCategory: Bool = false) {
        self.id = id
        self.nickname = nickname
        self.position = position
        self.isCategory = isCategory
    }
}
