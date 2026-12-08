import Foundation
import SakuraCordModels

extension DiscordRESTProvider {
    /// A server channel pinned to the top of the list is the FAVORITED bit of its channel override,
    /// sent through the same bulk guild-settings route as a DM pin (web build 670026).
    public func updateGuildChannelPin(guildID: GuildID, channelID: ChannelID, flags: UInt64) async throws {
        try await updateChannelNotificationSettings(
            guildID: guildID,
            channelID: channelID,
            override: ["flags": .number(Double(flags))]
        )
    }
}
