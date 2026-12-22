import Foundation

/// A server listed in Discord's public discovery directory. Opening one loads its `GuildProfile`.
public struct DiscoverableGuild: Decodable, Hashable, Identifiable, Sendable {
    public var id: GuildID
    public var name: String
    public var description: String?
    public var iconHash: String?
    public var memberCount: Int?
    public var onlineCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, description, iconHash = "icon"
        case memberCount = "approximate_member_count", onlineCount = "approximate_presence_count"
    }

    public var iconURL: URL? {
        iconHash.flatMap { URL(string: "https://cdn.discordapp.com/icons/\(id)/\($0).webp?size=128") }
    }
}

public struct DiscoverableGuildPage: Decodable, Sendable {
    public var guilds: [DiscoverableGuild]
    public var total: Int

    enum CodingKeys: String, CodingKey { case guilds, total, searchTotal = "total_count" }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guilds = try values.decode([DiscoverableGuild].self, forKey: .guilds)
        // Browsing reports `total`; searching reports `total_count`.
        total = try values.decodeIfPresent(Int.self, forKey: .total) ?? values.decode(Int.self, forKey: .searchTotal)
    }
}
