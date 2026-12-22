import Foundation
import SakuraCordModels

/// Server management. See docs/protocol/GUILDS.md, Server administration.
public extension DiscordRESTProvider {
    func serverSettings(in guildID: GuildID) async throws -> ServerSettings {
        let payload: ServerSettingsDTO = try await adminRead("/guilds/\(guildID)")
        return payload.domain
    }

    func serverWelcomeSettings(in guildID: GuildID) async throws -> ServerWelcomeSettings {
        async let welcome: WelcomeScreenDTO? = optionalAdminRead("/guilds/\(guildID)/welcome-screen")
        async let screening: ScreeningDTO? = optionalAdminRead("/guilds/\(guildID)/member-verification")
        let features = try await serverSettings(in: guildID).features
        let (screen, form) = try await (welcome, screening)
        return ServerWelcomeSettings(
            isWelcomeEnabled: features.contains("WELCOME_SCREEN_ENABLED"), welcomeDescription: screen?.description ?? "",
            isScreeningEnabled: features.contains("MEMBER_VERIFICATION_GATE_ENABLED"), rules: form?.rules ?? []
        )
    }

    func serverCategories(in guildID: GuildID) async throws -> [Channel] {
        let channels: [ChannelDTO] = try await adminRead("/guilds/\(guildID)/channels")
        return try channels.filter { $0.type == 4 }.map { try $0.domain(guildID: guildID) }.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }

    func serverBans(in guildID: GuildID, after userID: UserID?) async throws -> [ServerBan] {
        struct Ban: Decodable { var user: UserDTO; var reason: String? }
        var query = [URLQueryItem(name: "limit", value: "1000")]
        if let userID { query.append(URLQueryItem(name: "after", value: userID.description)) }
        let bans: [Ban] = try await adminRead("/guilds/\(guildID)/bans", query: query)
        return try bans.map { try ServerBan(user: $0.user.domain(), reason: $0.reason) }
    }

    func serverInvites(in guildID: GuildID) async throws -> [ServerActiveInvite] {
        struct Invite: Decodable {
            struct Channel: Decodable { var name: String? }
            var code: String
            var channel: Channel?
            var inviter: UserDTO?
            var uses: Int?
            var maxUses: Int?
            var expiresAt: String?
            enum CodingKeys: String, CodingKey {
                case code, channel, inviter, uses
                case maxUses = "max_uses"
                case expiresAt = "expires_at"
            }
        }
        let invites: [Invite] = try await adminRead("/guilds/\(guildID)/invites")
        return try invites.map {
            try ServerActiveInvite(
                code: $0.code, channelName: $0.channel?.name, inviterName: $0.inviter?.domain().displayName,
                uses: $0.uses ?? 0, maxUses: $0.maxUses ?? 0, expiresAt: $0.expiresAt.flatMap(Self.inviteDate)
            )
        }
    }

    func serverAutoModRules(in guildID: GuildID) async throws -> [ServerAutoModRule] {
        struct Rule: Decodable {
            struct Metadata: Decodable {
                var keywords: [String]?
                enum CodingKeys: String, CodingKey { case keywords = "keyword_filter" }
            }
            var id: String
            var name: String
            var enabled: Bool
            var triggerType: Int
            var metadata: Metadata?
            enum CodingKeys: String, CodingKey {
                case id, name, enabled
                case triggerType = "trigger_type"
                case metadata = "trigger_metadata"
            }
        }
        let rules: [Rule] = try await adminRead("/guilds/\(guildID)/auto-moderation/rules")
        return rules.map {
            ServerAutoModRule(id: $0.id, name: $0.name, triggerType: $0.triggerType, isEnabled: $0.enabled, keywords: $0.metadata?.keywords ?? [])
        }
    }

    func serverAuditLog(in guildID: GuildID, query: ServerAuditLogQuery) async throws -> ServerAuditLogPage {
        var items = [URLQueryItem(name: "limit", value: String(ServerAuditLogPage.size))]
        if let before = query.before { items.append(URLQueryItem(name: "before", value: before.description)) }
        if let userID = query.userID { items.append(URLQueryItem(name: "user_id", value: userID.description)) }
        if let targetID = query.targetID { items.append(URLQueryItem(name: "target_id", value: targetID.description)) }
        if let actionType = query.actionType { items.append(URLQueryItem(name: "action_type", value: String(actionType))) }
        let log: AuditLogDTO = try await adminRead("/guilds/\(guildID)/audit-logs", query: items)
        let users = try log.users.map { try $0.domain() }
        return ServerAuditLogPage(
            entries: log.entries.compactMap(\.domain), users: Dictionary(users.map { ($0.id, $0) }) { first, _ in first }
        )
    }

    /// Changes no local state: the Gateway reports what Discord accepted.
    func performServerAdmin(_ action: ServerAdminAction, in guildID: GuildID, reason: String?, verification: String?) async throws {
        let change = try await adminRequest(for: action, in: guildID)
        var headers: [String: String] = [:]
        if let verification { headers["X-Discord-MFA-Authorization"] = verification }
        if let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
            // Discord stores up to 512 characters, URL-encoded because a header can't carry Unicode or line breaks.
            headers["X-Audit-Log-Reason"] = String(reason.prefix(512)).addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        }
        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await perform(
                change.path, method: change.method, query: [], body: change.body, headers: headers,
                maximumAttempts: 1, arrayBody: change.arrayBody
            )
        } catch let error as URLError where error.code != .cancelled && error.code != .notConnectedToInternet {
            throw ServerAdminError.failed("Discord didn’t confirm this change. Check whether it was made before trying again.")
        }
        try checkAdminResponse(data, response)
    }

    func verifyServerAdmin(ticket: String, method: ServerAdminVerification.Method, code: String) async throws -> String {
        struct Verified: Decodable { var token: String }
        let (data, response) = try await perform(
            "/mfa/finish", method: "POST", query: [],
            body: ["ticket": .string(ticket), "mfa_type": .string(method.rawValue), "data": .string(code)], maximumAttempts: 1
        )
        guard (200 ..< 300).contains(response.statusCode) else {
            throw ServerAdminError.failed(
                response.statusCode == 429 ? "Too many attempts. Wait before trying again." : "That didn’t work. Check it and try again."
            )
        }
        return try JSONDecoder().decode(Verified.self, from: data).token
    }
}

private struct ServerAdminRequest {
    var path: String
    var method = "PATCH"
    var body: [String: JSONValue]?
    var arrayBody: [JSONValue]?
}

private extension DiscordRESTProvider {
    func adminRequest(for action: ServerAdminAction, in guildID: GuildID) async throws -> ServerAdminRequest {
        let guild = "/guilds/\(guildID)"
        switch action {
        case let .kick(userID):
            return .init(path: "\(guild)/members/\(userID)", method: "DELETE")
        case let .ban(userID, seconds):
            return .init(path: "\(guild)/bans/\(userID)", method: "PUT", body: ["delete_message_seconds": .number(Double(seconds))])
        case let .unban(userID):
            return .init(path: "\(guild)/bans/\(userID)", method: "DELETE")
        case let .timeout(userID, until):
            return .init(path: "\(guild)/members/\(userID)", body: [
                "communication_disabled_until": until.map { .string($0.ISO8601Format()) } ?? .null
            ])
        case let .setRole(roleID, userID, isAssigned):
            return .init(path: "\(guild)/members/\(userID)/roles/\(roleID)", method: isAssigned ? "PUT" : "DELETE")
        case .createRole, .updateRole, .deleteRole, .moveRoles:
            return try await roleRequest(for: action, in: guildID)
        case .createChannel, .updateChannel, .deleteChannel, .moveChannels, .setOverwrite, .deleteOverwrite:
            return channelRequest(for: action, guild: guild)
        case let .revokeInvite(code):
            return .init(path: "/invites/\(code)", method: "DELETE")
        case let .updateServer(settings):
            return .init(path: guild, body: Dictionary(settings.map(\.field)) { $1 })
        case let .setFeature(feature, isEnabled):
            return try await .init(path: guild, body: featureBody(feature, isEnabled: isEnabled, in: guildID))
        case let .updateWelcomeScreen(isEnabled, description):
            return .init(path: "\(guild)/welcome-screen", body: ["enabled": .bool(isEnabled), "description": .string(description)])
        case let .updateScreening(isEnabled, rules):
            return try await .init(path: "\(guild)/member-verification", body: screeningBody(isEnabled: isEnabled, rules: rules, in: guildID))
        case let .createKeywordRule(name, keywords):
            return .init(path: "\(guild)/auto-moderation/rules", method: "POST", body: [
                "name": .string(name), "enabled": .bool(true), "event_type": .number(1), "trigger_type": .number(1),
                "trigger_metadata": .object(["keyword_filter": .array(keywords.map(JSONValue.string))]),
                "actions": .array([.object(["type": .number(1), "metadata": .object([:])])])
            ])
        case let .setAutoModRule(id, isEnabled):
            return .init(path: "\(guild)/auto-moderation/rules/\(id)", body: ["enabled": .bool(isEnabled)])
        case let .deleteAutoModRule(id):
            return .init(path: "\(guild)/auto-moderation/rules/\(id)", method: "DELETE")
        case .requestTransferCode:
            return .init(path: "\(guild)/pincode", method: "PUT")
        case let .transferOwnership(userID, code):
            var body: [String: JSONValue] = ["owner_id": .string(userID.description)]
            if let code { body["code"] = .string(code) }
            return .init(path: guild, body: body)
        case .deleteServer:
            return .init(path: guild, method: "DELETE")
        }
    }

    func roleRequest(for action: ServerAdminAction, in guildID: GuildID) async throws -> ServerAdminRequest {
        let path = "/guilds/\(guildID)/roles"
        func body(_ edit: ServerRoleEdit, current: UInt64) -> [String: JSONValue] {
            var body: [String: JSONValue] = [:]
            if let name = edit.name { body["name"] = .string(name) }
            if let color = edit.colorHex { body["color"] = .number(Double(color)) }
            if let isMentionable = edit.isMentionable { body["mentionable"] = .bool(isMentionable) }
            if edit.granted | edit.revoked != 0 {
                body["permissions"] = .string(String(edit.permissions(applyingTo: current)))
            }
            return body
        }
        switch action {
        case let .createRole(edit):
            var values = body(edit, current: 0)
            // Without this, Discord copies @everyone's permissions into the new role.
            values["permissions"] = .string(String(edit.granted))
            return .init(path: path, method: "POST", body: values)
        case let .updateRole(roleID, edit):
            // The Gateway keeps this catalogue current, so it includes another administrator's latest edit.
            guard let role = try await guildRoleDTOs(in: guildID).first(where: { $0.id == roleID.description }),
                  let current = role.permissions.flatMap(UInt64.init)
            else { throw ServerAdminError.failed("This role no longer exists.") }
            return .init(path: "\(path)/\(roleID)", body: body(edit, current: current))
        case let .deleteRole(roleID):
            return .init(path: "\(path)/\(roleID)", method: "DELETE")
        case let .moveRoles(positions):
            return .init(path: path, arrayBody: positions.map(Self.position))
        default:
            preconditionFailure("Not a role action")
        }
    }

    func channelRequest(for action: ServerAdminAction, guild: String) -> ServerAdminRequest {
        switch action {
        case let .createChannel(name, type, parentID):
            return .init(path: "\(guild)/channels", method: "POST", body: [
                "name": .string(name), "type": .number(Double(type.rawValue)),
                "parent_id": parentID.map { .string($0.description) } ?? .null
            ])
        case let .updateChannel(channelID, edit):
            var body: [String: JSONValue] = [:]
            if let name = edit.name { body["name"] = .string(name) }
            if let topic = edit.topic { body["topic"] = .string(topic) }
            if let seconds = edit.slowmodeSeconds { body["rate_limit_per_user"] = .number(Double(seconds)) }
            if let isAgeRestricted = edit.isAgeRestricted { body["nsfw"] = .bool(isAgeRestricted) }
            return .init(path: "/channels/\(channelID)", body: body)
        case let .deleteChannel(channelID):
            return .init(path: "/channels/\(channelID)", method: "DELETE")
        case let .moveChannels(positions):
            return .init(path: "\(guild)/channels", arrayBody: positions.map(Self.position))
        case let .setOverwrite(channelID, overwrite):
            return .init(path: "/channels/\(channelID)/permissions/\(overwrite.id)", method: "PUT", body: [
                "type": .number(Double(overwrite.type)),
                "allow": .string(String(overwrite.allow)), "deny": .string(String(overwrite.deny))
            ])
        case let .deleteOverwrite(channelID, id):
            return .init(path: "/channels/\(channelID)/permissions/\(id)", method: "DELETE")
        default:
            preconditionFailure("Not a channel action")
        }
    }

    static func position<Kind>(_ id: Snowflake<Kind>, _ position: Int) -> JSONValue {
        .object(["id": .string(id.description), "position": .number(Double(position))])
    }

    /// `features` replaces the whole list, so it is read again right before the write.
    func featureBody(_ feature: ServerFeature, isEnabled: Bool, in guildID: GuildID) async throws -> [String: JSONValue] {
        let current = try await serverSettings(in: guildID)
        var features = current.features
        if isEnabled { features.insert(feature.rawValue) } else { features.remove(feature.rawValue) }
        var body: [String: JSONValue] = ["features": .array(features.sorted().map(JSONValue.string))]
        if feature == .community, isEnabled {
            // Discord's requirements for a Community server. An ID of 1 asks it to create the channel.
            body["rules_channel_id"] = .string(current.rulesChannelID?.description ?? "1")
            body["public_updates_channel_id"] = .string(current.updatesChannelID?.description ?? "1")
            body["verification_level"] = .number(Double(max(1, current.verificationLevel)))
            body["explicit_content_filter"] = .number(2)
            body["default_message_notifications"] = .number(1)
        }
        return body
    }

    /// Replaces only the rules, keeping any questions the server also asks.
    func screeningBody(isEnabled: Bool, rules: [String], in guildID: GuildID) async throws -> [String: JSONValue] {
        let current: ScreeningDTO? = try await optionalAdminRead("/guilds/\(guildID)/member-verification")
        var fields = (current?.fields ?? []).filter { !ScreeningDTO.isRules($0) }
        if !rules.isEmpty {
            fields.insert(.object([
                "field_type": .string("TERMS"), "label": .string("Read and agree to the server rules"),
                "description": .null, "automations": .null, "required": .bool(true), "values": .array(rules.map(JSONValue.string))
            ]), at: 0)
        }
        return ["enabled": .bool(isEnabled), "form_fields": .array(fields)]
    }

    func adminRead<Response: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> Response {
        try await request(path, query: query) { status, code in Self.adminFailure(status: status, code: code) }
    }

    /// `nil` where the server hasn't set the resource up.
    func optionalAdminRead<Response: Decodable>(_ path: String) async throws -> Response? {
        let (data, response) = try await perform(path, method: "GET", query: [], body: nil)
        if response.statusCode == 404 { return nil }
        return try decodedResponse(data, response, method: "GET", path: path) { Self.adminFailure(status: $0, code: $1) }
    }

    func checkAdminResponse(_ data: Data, _ response: HTTPURLResponse) throws {
        guard !(200 ..< 300).contains(response.statusCode) else { return }
        let code = Self.discordErrorCode(from: data)
        if code == 60003 {
            let challenge = try JSONDecoder().decode(MFAChallengeDTO.self, from: data).mfa
            throw ServerAdminError.verificationRequired(.init(
                ticket: challenge.ticket,
                methods: ServerAdminVerification.Method.allCases.filter { method in
                    challenge.methods.contains { $0.type == method.rawValue || (method == .backup && $0.backupCodesAllowed == true) }
                }
            ))
        }
        throw Self.adminFailure(status: response.statusCode, code: code) ?? unexplainedFailure(data, response)
    }

    static func adminFailure(status: Int, code: Int?) -> (any Error)? {
        let reason: String? = switch code {
        case 50001, 50013: "You don’t have permission to do this, or your highest role isn’t above theirs."
        case 10003: "This channel no longer exists."
        case 10006: "This invite no longer exists."
        case 10007, 10013: "This person is no longer in the server."
        case 10011: "This role no longer exists."
        case 10026: "This person isn’t banned."
        case 30005: "This server has reached Discord’s role limit."
        case 30013: "This server has reached Discord’s channel limit."
        case 50035: "Discord didn’t accept one of these values."
        case 50074: "A Community server needs this channel. Choose another one for it first."
        case 60002: "That code didn’t work. Check it and try again."
        default: status == 429 ? "Discord is limiting server changes. Wait before trying again." : nil
        }
        return reason.map(ServerAdminError.failed)
    }
}

private extension ServerSetting {
    var field: (String, JSONValue) {
        func channel(_ id: ChannelID?) -> JSONValue { id.map { .string($0.description) } ?? .null }
        return switch self {
        case let .name(value): ("name", .string(value))
        case let .icon(value): ("icon", value?.dataURI ?? .null)
        case let .description(value): ("description", .string(value))
        case let .verificationLevel(value): ("verification_level", .number(Double(value)))
        case let .contentFilter(value): ("explicit_content_filter", .number(Double(value)))
        case let .defaultNotifications(value): ("default_message_notifications", .number(Double(value)))
        case let .rulesChannel(value): ("rules_channel_id", channel(value))
        case let .updatesChannel(value): ("public_updates_channel_id", channel(value))
        case let .systemChannel(value): ("system_channel_id", channel(value))
        case let .safetyAlertsChannel(value): ("safety_alerts_channel_id", channel(value))
        }
    }
}

private struct ServerSettingsDTO: Decodable {
    var name: String
    var description: String?
    var ownerID: String?
    var features: Set<String>?
    var verificationLevel: Int?
    var contentFilter: Int?
    var defaultNotifications: Int?
    var rulesChannelID: String?
    var updatesChannelID: String?
    var systemChannelID: String?
    var safetyAlertsChannelID: String?

    enum CodingKeys: String, CodingKey {
        case name, description, features
        case ownerID = "owner_id"
        case verificationLevel = "verification_level"
        case contentFilter = "explicit_content_filter"
        case defaultNotifications = "default_message_notifications"
        case rulesChannelID = "rules_channel_id"
        case updatesChannelID = "public_updates_channel_id"
        case systemChannelID = "system_channel_id"
        case safetyAlertsChannelID = "safety_alerts_channel_id"
    }

    var domain: ServerSettings {
        ServerSettings(
            name: name, description: description ?? "", ownerID: ownerID.flatMap { UserID($0) }, features: features ?? [],
            verificationLevel: verificationLevel ?? 0, contentFilter: contentFilter ?? 0, defaultNotifications: defaultNotifications ?? 0,
            rulesChannelID: rulesChannelID.flatMap { ChannelID($0) }, updatesChannelID: updatesChannelID.flatMap { ChannelID($0) },
            systemChannelID: systemChannelID.flatMap { ChannelID($0) }, safetyAlertsChannelID: safetyAlertsChannelID.flatMap { ChannelID($0) }
        )
    }
}

private struct WelcomeScreenDTO: Decodable { var description: String? }

private struct ScreeningDTO: Decodable {
    var fields: [JSONValue]
    enum CodingKeys: String, CodingKey { case fields = "form_fields" }

    static func isRules(_ field: JSONValue) -> Bool {
        guard case let .object(values) = field else { return false }
        return values["field_type"] == .string("TERMS")
    }

    var rules: [String] {
        guard case let .object(field)? = fields.first(where: Self.isRules), case let .array(values)? = field["values"] else { return [] }
        return values.compactMap { if case let .string(rule) = $0 { rule } else { nil } }
    }
}

private struct MFAChallengeDTO: Decodable {
    struct Challenge: Decodable {
        var ticket: String
        var methods: [Method]
    }
    struct Method: Decodable {
        var type: String
        var backupCodesAllowed: Bool?
        enum CodingKeys: String, CodingKey {
            case type
            case backupCodesAllowed = "backup_codes_allowed"
        }
    }
    var mfa: Challenge
}

private struct AuditLogDTO: Decodable {
    struct Change: Decodable {
        var key: String
        var oldValue: JSONValue?
        var newValue: JSONValue?
        enum CodingKeys: String, CodingKey {
            case key
            case oldValue = "old_value"
            case newValue = "new_value"
        }
    }

    struct Entry: Decodable {
        var id: String
        var actionType: Int
        var userID: String?
        var targetID: String?
        var reason: String?
        var changes: [Change]?
        var options: [String: JSONValue]?
        enum CodingKeys: String, CodingKey {
            case id, reason, changes, options
            case actionType = "action_type"
            case userID = "user_id"
            case targetID = "target_id"
        }

        var domain: ServerAuditLogEntry? {
            guard let id = AuditLogEntryID(id) else { return nil }
            return ServerAuditLogEntry(
                id: id, actionType: actionType, userID: userID.flatMap { UserID($0) }, targetID: targetID, reason: reason,
                changes: (changes ?? []).map {
                    .init(key: $0.key, oldValue: $0.oldValue?.auditText, newValue: $0.newValue?.auditText)
                },
                options: (options ?? [:]).compactMapValues(\.auditText)
            )
        }
    }

    var entries: [Entry]
    var users: [UserDTO]
    enum CodingKeys: String, CodingKey {
        case users
        case entries = "audit_log_entries"
    }
}

private extension JSONValue {
    /// A changed value as text; a role or other object reads as its name.
    var auditText: String? {
        switch self {
        case let .string(value): value
        case let .number(value): value.formatted(.number.grouping(.never))
        case let .bool(value): value ? "On" : "Off"
        case let .array(values): values.compactMap(\.auditText).joined(separator: ", ")
        case let .object(fields): fields["name"]?.auditText ?? fields["id"]?.auditText
        case .null: nil
        }
    }
}
