import Foundation
import SakuraCordModels

extension Guild {
    /// A server's banner as the channel list shows it; animated ones carry an `a_` hash prefix.
    static func makeBannerURL(guildID: GuildID, hash: String) -> URL? {
        URL(string: "https://cdn.discordapp.com/banners/\(guildID)/\(hash).webp?size=480&animated=\(hash.hasPrefix("a_") ? "true" : "false")")
    }
}

struct GuildDTO: Decodable {
    var id: String
    var name: String
    var icon: String?
    var banner: String?
    var homeHeader: String?
    var owner: Bool?
    var permissions: String?
    var rulesChannelID: String?
    var features: Set<String>?
    var profile: GuildProfileTagDTO?
    var defaultMessageNotifications: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, icon, banner, owner, permissions, features, profile
        case homeHeader = "home_header"
        case rulesChannelID = "rules_channel_id"
        case defaultMessageNotifications = "default_message_notifications"
    }

    func domain() throws -> Guild {
        guard let id = GuildID(id) else {
            throw ChatProviderError.invalidRequest("Discord returned an invalid guild identifier.")
        }
        let iconURL = icon.flatMap { hash in
            URL(
                string:
                "https://cdn.discordapp.com/icons/\(id)/\(hash).webp?size=128&animated=\(hash.hasPrefix("a_") ? "true" : "false")"
            )
        }
        return Guild(
            id: id,
            name: name,
            iconURL: iconURL,
            isOwnedByCurrentUser: owner,
            currentUserPermissions: permissions.flatMap(UInt64.init),
            rulesChannelID: rulesChannelID.flatMap(ChannelID.init),
            features: features ?? [],
            guideHeaderURL: homeHeader.flatMap { URL(string: "https://cdn.discordapp.com/home-headers/\(id)/\($0).png?size=2048") },
            bannerURL: banner.flatMap { Guild.makeBannerURL(guildID: id, hash: $0) },
            profileTag: profile?.domain(guildID: id),
            defaultMessageNotifications:
                defaultMessageNotifications.flatMap(MessageNotificationLevel.init(rawValue:))
                ?? .onlyMentions
        )
    }
}

struct GuildActivityEmojiDTO: Decodable {
    var name: String?
    var id: String?
    var animated: Bool?
}

struct GuildActivityDTO: Decodable {
    var name: String?
    var type: Int?
    var state: String?
    var details: String?
    var emoji: GuildActivityEmojiDTO?
    var assets: Assets?
    var timestamps: Timestamps?
    var applicationID: String?
    var url: String?
    /// Spotify's track ID.
    var syncID: String?

    struct Assets: Decodable {
        var largeImage: String?
        var largeText: String?

        enum CodingKeys: String, CodingKey {
            case largeImage = "large_image"
            case largeText = "large_text"
        }
    }

    /// Milliseconds since 1970.
    struct Timestamps: Decodable {
        var start: Double?
        var end: Double?
    }

    enum CodingKeys: String, CodingKey {
        case name, type, state, details, emoji, assets, timestamps, url
        case applicationID = "application_id"
        case syncID = "sync_id"
    }

    var profileActivity: ProfileActivity? {
        guard let type, type != 4, let name, !name.isEmpty else { return nil }
        return ProfileActivity(
            type: type,
            name: name,
            details: details,
            state: state,
            imageText: assets?.largeText,
            imageURL: assets?.largeImage.flatMap(artworkURL),
            start: timestamps?.start.map { Date(timeIntervalSince1970: $0 / 1000) },
            end: timestamps?.end.map { Date(timeIntervalSince1970: $0 / 1000) },
            url: name == "Spotify" ? syncID.flatMap { URL(string: "https://open.spotify.com/track/\($0)") } : url.flatMap(URL.init),
            applicationID: applicationID
        )
    }

    /// Discord's asset keys: `spotify:` covers, `mp:` proxied images (also sent without the prefix),
    /// a direct web address, or an application asset ID.
    private func artworkURL(_ key: String) -> URL? {
        if key.hasPrefix("spotify:") { return URL(string: "https://i.scdn.co/image/\(key.dropFirst(8))") }
        if key.hasPrefix("mp:") { return URL(string: "https://media.discordapp.net/\(key.dropFirst(3))") }
        if key.hasPrefix("external/") { return URL(string: "https://media.discordapp.net/\(key)") }
        if key.hasPrefix("attachments/") { return URL(string: "https://cdn.discordapp.com/\(key)") }
        // Rich presence from a game or bot may carry the image's own address, as Roblox's does.
        if key.hasPrefix("https://") { return URL(string: key) }
        guard let applicationID else { return nil }
        return URL(string: "https://cdn.discordapp.com/app-assets/\(applicationID)/\(key).png")
    }

    var displayText: String? {
        let activityState = state.flatMap { $0.isEmpty ? nil : $0 }
        if type == 4 {
            let emojiText = emoji.flatMap { emoji -> String? in
                if let id = emoji.id {
                    return "<\(emoji.animated == true ? "a" : ""):\(emoji.name ?? "emoji"):\(id)>"
                }
                return emoji.name
            }
            let parts = [emojiText, activityState].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
        return activityState ?? name
    }
}

extension [GuildActivityDTO] {
    var memberListActivity: GuildActivityDTO? {
        first(where: { $0.type == 2 }) ?? first(where: { $0.type != 4 })
    }
}

struct GuildPresenceDTO: Decodable {
    var status: String?
    var activities: [GuildActivityDTO]?
    var clientStatus: ClientStatusDTO?

    enum CodingKeys: String, CodingKey {
        case status, activities
        case clientStatus = "client_status"
    }
}

/// Per-platform statuses from a Gateway presence. Discord omits a platform
/// key when the user has no session on it.
struct ClientStatusDTO: Decodable {
    var desktop: String?
    var mobile: String?
    var web: String?

    /// Retain all visible mobile states; presentation chooses the status color.
    /// A desktop or web session continues to suppress the mobile-only flag.
    var isMobileOnly: Bool {
        guard let mobile, PresenceStatus(rawValue: mobile)?.isVisibleOnline == true else { return false }
        return desktop == nil && web == nil
    }
}

struct GuildMemberDTO: Decodable {
    var user: UserDTO
    var nick: String?
    var roles: [String]?
    var presence: GuildPresenceDTO?
    var avatar: String?
    var banner: String?
    var bio: String?
    var pending: Bool?
    var flags: UInt64?
    var communicationDisabledUntil: String?
    var joinedAt: String?
    var avatarDecorationData: UserDTO.AvatarDecorationDTO?
    var collectibles: UserCollectiblesDTO?
    var displayNameStyles: UserDTO.DisplayNameStyleDTO?
    var includesCommunicationDisabledUntil = true

    enum CodingKeys: String, CodingKey {
        case user, nick, roles, presence, avatar, banner, bio, pending, flags, collectibles
        case joinedAt = "joined_at"
        case communicationDisabledUntil = "communication_disabled_until"
        case avatarDecorationData = "avatar_decoration_data"
        case displayNameStyles = "display_name_styles"
    }

    func domain(
        currentUserID: UserID?,
        currentStatus: PresenceStatus,
        presence overridePresence: GuildPresenceDTO? = nil,
        guildRoles: [GuildRoleDTO] = [],
        guildRoleCatalog: GuildMemberRoleCatalog? = nil,
        guildID: GuildID? = nil,
        previousCommunicationDisabledUntil: Date? = nil
    ) throws -> Member {
        var domainUser = try user.domain()
        let globalDisplayName = domainUser.displayName
        var scopedDTO = user
        scopedDTO.avatarDecorationData = avatarDecorationData
        scopedDTO.collectibles = collectibles
        scopedDTO.displayNameStyles = displayNameStyles
        let scopedUser = try scopedDTO.domain()
        let cosmetics = GuildProfileCosmetics(
            avatarDecorationURL: scopedUser.avatarDecorationURL,
            nameplate: scopedUser.nameplate,
            displayNameStyle: scopedUser.displayNameStyle
        )
        domainUser = cosmetics.applying(to: domainUser)
        if let nick, !nick.isEmpty {
            domainUser.displayName = nick
        }
        let guildAvatarURL = guildAvatarURL(guildID: guildID, userID: domainUser.id)
        if let guildAvatarURL {
            domainUser.avatarURL = guildAvatarURL
        }
        let status =
            domainUser.id == currentUserID
                ? currentStatus
                : (overridePresence ?? presence)?.status.flatMap(PresenceStatus.init(rawValue:))
                ?? .offline
        let memberRoleIDs = Set(roles ?? [])
        let catalogEntries = guildRoleCatalog?.entries(matching: memberRoleIDs)
        let matchingRoles = catalogEntries?.map(\.dto)
            ?? guildRoles.filter { memberRoleIDs.contains($0.id) }
        let categoryRole = matchingRoles
                .filter(\.hoist)
                .max { lhs, rhs in
                    if lhs.position != rhs.position {
                        return lhs.position < rhs.position
                    }
                    return lhs.id < rhs.id
                }
        let domainRoles = if let catalogEntries {
            catalogEntries
                .sorted { $0.dto.position > $1.dto.position }
                .compactMap(\.domain)
        } else {
            matchingRoles
                .sorted { $0.position > $1.position }
                .compactMap(\.domain)
        }
        let activities = (overridePresence ?? presence)?.activities ?? []
        let customStatus = activities.first(where: { $0.type == 4 })?.displayText
        let primaryActivity = activities.memberListActivity
        var member = Member(
            user: domainUser,
            roleName: categoryRole?.name ?? "Member",
            status: status,
            roleID: categoryRole.flatMap { RoleID($0.id) },
            rolePosition: categoryRole?.position,
            isRoleCategory: categoryRole != nil,
            roleIDs: (roles ?? []).compactMap(RoleID.init),
            roles: domainRoles,
            guildAvatarURL: guildAvatarURL,
            globalDisplayName: globalDisplayName,
            guildNickname: nick,
            guildProfileCosmetics: cosmetics,
            activityText: primaryActivity?.displayText ?? customStatus,
            customStatus: customStatus,
            isListeningToMusic: primaryActivity?.type == 2,
            isMobileOnly: (overridePresence ?? presence)?.clientStatus?.isMobileOnly ?? false,
            isPending: pending,
            flags: flags,
            communicationDisabledUntil: includesCommunicationDisabledUntil
                ? communicationDisabledUntil.flatMap(DiscordDate.parse) : previousCommunicationDisabledUntil,
            joinedAt: joinedAt.flatMap(DiscordDate.parse)
        )
        member.activities = activities.compactMap(\.profileActivity)
        return member
    }

    private func guildAvatarURL(guildID: GuildID?, userID: UserID) -> URL? {
        guard let avatar, let guildID else { return nil }
        return URL(
            string:
            "https://cdn.discordapp.com/guilds/\(guildID)/users/\(userID)/avatars/\(avatar).webp?size=128&animated=\(avatar.hasPrefix("a_") ? "true" : "false")"
        )
    }
}

extension GuildMemberDTO {
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        user = try values.decode(UserDTO.self, forKey: .user)
        nick = try values.decodeIfPresent(String.self, forKey: .nick)
        roles = try values.decodeIfPresent([String].self, forKey: .roles)
        presence = try values.decodeIfPresent(GuildPresenceDTO.self, forKey: .presence)
        avatar = try values.decodeIfPresent(String.self, forKey: .avatar)
        banner = try values.decodeIfPresent(String.self, forKey: .banner)
        bio = try values.decodeIfPresent(String.self, forKey: .bio)
        pending = try values.decodeIfPresent(Bool.self, forKey: .pending)
        flags = try values.decodeIfPresent(UInt64.self, forKey: .flags)
        communicationDisabledUntil = try values.decodeIfPresent(String.self, forKey: .communicationDisabledUntil)
        joinedAt = try values.decodeIfPresent(String.self, forKey: .joinedAt)
        avatarDecorationData = try values.decodeIfPresent(UserDTO.AvatarDecorationDTO.self, forKey: .avatarDecorationData)
        collectibles = try values.decodeIfPresent(UserCollectiblesDTO.self, forKey: .collectibles)
        displayNameStyles = try values.decodeIfPresent(UserDTO.DisplayNameStyleDTO.self, forKey: .displayNameStyles)
        includesCommunicationDisabledUntil = values.contains(.communicationDisabledUntil)
    }
}

struct GuildRoleColorsDTO: Decodable {
    var primaryColor: UInt32?
    var secondaryColor: UInt32?

    enum CodingKeys: String, CodingKey {
        case primaryColor = "primary_color"
        case secondaryColor = "secondary_color"
    }
}

struct GuildRoleDTO: Decodable {
    private struct Tags: Decodable {
        var isPurchasableSubscription: Bool

        enum CodingKeys: String, CodingKey {
            case subscriptionListingID = "subscription_listing_id"
            case availableForPurchase = "available_for_purchase"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            isPurchasableSubscription = try values.decodeIfPresent(String.self, forKey: .subscriptionListingID) != nil
                && values.contains(.availableForPurchase)
        }
    }

    var id: String
    var name: String
    var position: Int
    var hoist: Bool
    var color: UInt32?
    private var colors: GuildRoleColorsDTO?
    var icon: String?
    var unicodeEmoji: String?
    var mentionable: Bool?
    var permissions: String?
    private var tags: Tags?
    enum CodingKeys: String, CodingKey {
        case id, name, position, hoist, color, colors, icon
        case unicodeEmoji = "unicode_emoji"
        case mentionable, permissions, tags
    }

    var domain: GuildRole? {
        guard let id = RoleID(id) else { return nil }
        let colorHex = colors?.primaryColor.flatMap { $0 == 0 ? nil : $0 }
            ?? color.flatMap { $0 == 0 ? nil : $0 }
        let iconURL = icon.flatMap {
            URL(string: "https://cdn.discordapp.com/role-icons/\(id)/\($0).png?size=32")
        }
        return GuildRole(
            id: id,
            name: name,
            position: position,
            colorHex: colorHex,
            secondaryColorHex: colors?.secondaryColor.flatMap { $0 == 0 ? nil : $0 },
            iconURL: iconURL,
            unicodeEmoji: unicodeEmoji,
            isMentionable: mentionable ?? false,
            permissions: permissions.flatMap(UInt64.init),
            isPurchasableSubscription: tags?.isPurchasableSubscription ?? false
        )
    }
}

struct GatewayGuildMembersChunkDTO: Decodable {
    var guildID: String
    var members: [GuildMemberDTO]
    var chunkIndex: Int
    var chunkCount: Int
    var notFound: [String]?

    enum CodingKeys: String, CodingKey {
        case guildID = "guild_id"
        case members
        case chunkIndex = "chunk_index"
        case chunkCount = "chunk_count"
        case notFound = "not_found"
    }
}
