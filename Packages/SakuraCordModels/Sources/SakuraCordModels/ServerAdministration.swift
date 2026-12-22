import Foundation

/// One administrative change. Discord checks the account's permissions, enforces the result and records it in the audit log.
public enum ServerAdminAction: Hashable, Sendable {
    case kick(UserID)
    case ban(UserID, deleteMessageSeconds: Int)
    case unban(UserID)
    /// `nil` ends the timeout now.
    case timeout(UserID, until: Date?)
    case setRole(RoleID, UserID, isAssigned: Bool)

    case createRole(ServerRoleEdit)
    case updateRole(RoleID, ServerRoleEdit)
    case deleteRole(RoleID)
    /// Positions for the roles that moved.
    case moveRoles([RoleID: Int])

    case createChannel(name: String, type: ServerChannelType, parentID: ChannelID?)
    case updateChannel(ChannelID, ServerChannelEdit)
    case deleteChannel(ChannelID)
    case moveChannels([ChannelID: Int])
    case setOverwrite(ChannelID, ChannelPermissionOverwrite)
    case deleteOverwrite(ChannelID, id: String)

    case revokeInvite(code: String)
    case updateServer([ServerSetting])
    /// Adds or removes one guild feature, keeping the others as Discord has them now.
    case setFeature(ServerFeature, isEnabled: Bool)
    case updateWelcomeScreen(isEnabled: Bool, description: String)
    case updateScreening(isEnabled: Bool, rules: [String])
    case createKeywordRule(name: String, keywords: [String])
    case setAutoModRule(id: String, isEnabled: Bool)
    case deleteAutoModRule(id: String)

    /// Emails the owner the code a transfer needs when the account has no two-factor authentication.
    case requestTransferCode
    case transferOwnership(UserID, code: String?)
    case deleteServer
}

public struct ServerRoleEdit: Hashable, Sendable {
    public var name: String?
    /// 0 is Discord's default colour.
    public var colorHex: UInt32?
    public var isMentionable: Bool?
    /// Applied to the role's permissions at the time of saving, so another administrator's change survives.
    public var granted: UInt64 = 0
    public var revoked: UInt64 = 0

    public init(name: String? = nil, colorHex: UInt32? = nil, isMentionable: Bool? = nil) {
        self.name = name
        self.colorHex = colorHex
        self.isMentionable = isMentionable
    }

    public func permissions(applyingTo current: UInt64) -> UInt64 { (current | granted) & ~revoked }
}

public enum ServerChannelType: Int, CaseIterable, Hashable, Sendable {
    case text = 0, voice = 2, category = 4, announcement = 5, forum = 15
}

public struct ServerChannelEdit: Hashable, Sendable {
    public var name: String?
    public var topic: String?
    public var slowmodeSeconds: Int?
    public var isAgeRestricted: Bool?

    public init() {}
}

public enum ServerFeature: String, Hashable, Sendable {
    case community = "COMMUNITY"
    case discoverable = "DISCOVERABLE"
    case invitesPaused = "INVITES_DISABLED"
}

public enum ServerSetting: Hashable, Sendable {
    case name(String)
    case icon(ProfileImageUpload?)
    case description(String)
    case verificationLevel(Int)
    case contentFilter(Int)
    case defaultNotifications(Int)
    case rulesChannel(ChannelID?)
    case updatesChannel(ChannelID?)
    case systemChannel(ChannelID?)
    case safetyAlertsChannel(ChannelID?)
}

public struct ServerSettings: Hashable, Sendable {
    public var name: String
    public var description: String
    public var ownerID: UserID?
    public var features: Set<String>
    public var verificationLevel: Int
    public var contentFilter: Int
    public var defaultNotifications: Int
    public var rulesChannelID: ChannelID?
    public var updatesChannelID: ChannelID?
    public var systemChannelID: ChannelID?
    public var safetyAlertsChannelID: ChannelID?

    public init(
        name: String, description: String = "", ownerID: UserID? = nil, features: Set<String> = [],
        verificationLevel: Int = 0, contentFilter: Int = 0, defaultNotifications: Int = 0,
        rulesChannelID: ChannelID? = nil, updatesChannelID: ChannelID? = nil,
        systemChannelID: ChannelID? = nil, safetyAlertsChannelID: ChannelID? = nil
    ) {
        self.name = name
        self.description = description
        self.ownerID = ownerID
        self.features = features
        self.verificationLevel = verificationLevel
        self.contentFilter = contentFilter
        self.defaultNotifications = defaultNotifications
        self.rulesChannelID = rulesChannelID
        self.updatesChannelID = updatesChannelID
        self.systemChannelID = systemChannelID
        self.safetyAlertsChannelID = safetyAlertsChannelID
    }

    public func has(_ feature: ServerFeature) -> Bool { features.contains(feature.rawValue) }
}

/// The welcome screen and the rules new members agree to.
public struct ServerWelcomeSettings: Hashable, Sendable {
    public var isWelcomeEnabled: Bool
    public var welcomeDescription: String
    public var isScreeningEnabled: Bool
    public var rules: [String]

    public init(isWelcomeEnabled: Bool = false, welcomeDescription: String = "", isScreeningEnabled: Bool = false, rules: [String] = []) {
        self.isWelcomeEnabled = isWelcomeEnabled
        self.welcomeDescription = welcomeDescription
        self.isScreeningEnabled = isScreeningEnabled
        self.rules = rules
    }
}

public struct ServerBan: Identifiable, Hashable, Sendable {
    public var user: User
    public var reason: String?
    public var id: UserID { user.id }

    public init(user: User, reason: String?) {
        self.user = user
        self.reason = reason
    }
}

public struct ServerActiveInvite: Identifiable, Hashable, Sendable {
    public var code: String
    public var channelName: String?
    public var inviterName: String?
    public var uses: Int
    public var maxUses: Int
    public var expiresAt: Date?
    public var id: String { code }

    public init(code: String, channelName: String?, inviterName: String?, uses: Int, maxUses: Int, expiresAt: Date?) {
        self.code = code
        self.channelName = channelName
        self.inviterName = inviterName
        self.uses = uses
        self.maxUses = maxUses
        self.expiresAt = expiresAt
    }
}

public struct ServerAutoModRule: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var triggerType: Int
    public var isEnabled: Bool
    public var keywords: [String]

    public init(id: String, name: String, triggerType: Int, isEnabled: Bool, keywords: [String]) {
        self.id = id
        self.name = name
        self.triggerType = triggerType
        self.isEnabled = isEnabled
        self.keywords = keywords
    }
}

public struct ServerAuditLogQuery: Hashable, Sendable {
    public var actionType: Int?
    public var userID: UserID?
    public var targetID: UserID?
    /// Entries older than this one.
    public var before: AuditLogEntryID?

    public init(actionType: Int? = nil, userID: UserID? = nil, targetID: UserID? = nil, before: AuditLogEntryID? = nil) {
        self.actionType = actionType
        self.userID = userID
        self.targetID = targetID
        self.before = before
    }
}

public enum AuditLogEntryTag: Sendable {}
public typealias AuditLogEntryID = Snowflake<AuditLogEntryTag>

public struct ServerAuditLogEntry: Identifiable, Hashable, Sendable {
    public struct Change: Hashable, Sendable {
        public var key: String
        public var oldValue: String?
        public var newValue: String?

        public init(key: String, oldValue: String?, newValue: String?) {
            self.key = key
            self.oldValue = oldValue
            self.newValue = newValue
        }
    }

    public var id: AuditLogEntryID
    public var actionType: Int
    public var userID: UserID?
    public var targetID: String?
    public var reason: String?
    public var changes: [Change]
    public var options: [String: String]
    public var date: Date { id.createdAt }

    public init(
        id: AuditLogEntryID, actionType: Int, userID: UserID?, targetID: String?, reason: String?,
        changes: [Change], options: [String: String]
    ) {
        self.id = id
        self.actionType = actionType
        self.userID = userID
        self.targetID = targetID
        self.reason = reason
        self.changes = changes
        self.options = options
    }
}

public struct ServerAuditLogPage: Sendable {
    public static let size = 50
    public var entries: [ServerAuditLogEntry]
    public var users: [UserID: User]

    public init(entries: [ServerAuditLogEntry], users: [UserID: User]) {
        self.entries = entries
        self.users = users
    }
}

/// Discord wants the account confirmed before it accepts the change.
public struct ServerAdminVerification: Hashable, Sendable {
    public enum Method: String, CaseIterable, Hashable, Sendable {
        case totp, backup, password
    }

    public var ticket: String
    /// The offered methods SakuraCord can complete; empty when only a security key or text message would do.
    public var methods: [Method]

    public init(ticket: String, methods: [Method]) {
        self.ticket = ticket
        self.methods = methods
    }
}

public enum ServerAdminError: LocalizedError, Equatable, Sendable {
    case verificationRequired(ServerAdminVerification)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .verificationRequired: "Discord needs you to confirm it’s you first."
        case let .failed(reason): reason
        }
    }
}
