import Foundation
import SakuraCordModels

public extension DiscordRESTProvider {
    func serverTemplate(_ code: String) async throws -> ServerTemplate {
        struct Payload: Decodable {
            struct Source: Decodable { var channels: [Channel] }
            struct Channel: Decodable { var name: String; var type: Int }
            var code: String
            var name: String
            var description: String?
            var source: Source
            enum CodingKeys: String, CodingKey {
                case code, name, description
                case source = "serialized_source_guild"
            }
        }
        let payload: Payload = try await request("/guilds/templates/\(code)") { status, _ in
            status == 404 ? ServerInviteError.failed("This template doesn’t exist or was deleted.") : nil
        }
        return ServerTemplate(
            code: payload.code, name: payload.name, description: payload.description,
            // Type 4 is a category.
            channelNames: payload.source.channels.filter { $0.type != 4 }.map(\.name)
        )
    }

    /// Creates the server once. Gateway's `GUILD_CREATE`, not this response, adds it to the catalogue.
    func createServer(_ draft: ServerCreationDraft) async throws -> GuildID {
        var body: [String: JSONValue] = ["name": .string(draft.name), "icon": draft.icon?.dataURI ?? .null]
        let path: String
        if let code = draft.templateCode {
            path = "/guilds/templates/\(code)"
        } else {
            path = "/guilds"
            if !draft.description.isEmpty { body["description"] = .string(draft.description) }
        }
        let unconfirmed = ServerInviteError.failed(
            "Discord didn’t confirm whether the server was created. Check your server list before trying again."
        )
        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await perform(path, method: "POST", query: [], body: body, maximumAttempts: 1)
        } catch let error as URLError where error.code != .cancelled && error.code != .notConnectedToInternet {
            throw unconfirmed
        }
        guard response.statusCode < 500 else { throw unconfirmed }
        try checkInviteResponse(data, response)
        struct Created: Decodable { var id: String }
        guard let id = (try? JSONDecoder().decode(Created.self, from: data)).flatMap({ GuildID($0.id) }) else { throw unconfirmed }
        return id
    }

    /// Applies what creation itself can't carry, and returns the parts Discord didn't accept.
    /// Nothing is repeated: a second attempt could add a second rules or announcement channel.
    func finishServerSetup(_ draft: ServerCreationDraft, in guildID: GuildID) async -> [ServerSetupStep] {
        var unfinished: [ServerSetupStep] = []
        if draft.templateCode != nil, !draft.description.isEmpty {
            do {
                try await changeServer("/guilds/\(guildID)", body: ["description": .string(draft.description)])
            } catch { unfinished.append(.description) }
        }
        guard let community = draft.community else { return unfinished }

        let rulesChannelID: ChannelID
        do {
            rulesChannelID = try await enableCommunity(in: guildID, verification: community.verification)
        } catch { return unfinished + [.community] }

        if !community.rules.isEmpty {
            do {
                _ = try await send(SendMessageDraft(channelID: rulesChannelID, content: community.rules.joined(separator: "\n")))
            } catch { unfinished.append(.rules) }
        }
        var welcomeChannels = [Self.welcomeChannel(rulesChannelID.description, "Read the rules", emoji: "📜")]
        if community.createsAnnouncementChannel {
            do {
                struct Created: Decodable { var id: String }
                let data = try await changeServer(
                    "/guilds/\(guildID)/channels", method: "POST", body: ["name": .string("announcements"), "type": .number(5)]
                )
                let channel = try JSONDecoder().decode(Created.self, from: data)
                welcomeChannels.append(Self.welcomeChannel(channel.id, "See what’s new", emoji: "📣"))
            } catch { unfinished.append(.announcements) }
        }
        if !community.welcomeMessage.isEmpty {
            do {
                try await changeServer("/guilds/\(guildID)/welcome-screen", body: [
                    "enabled": .bool(true), "description": .string(community.welcomeMessage),
                    "welcome_channels": .array(welcomeChannels)
                ])
            } catch { unfinished.append(.welcomeScreen) }
        }
        if community.screensMembers {
            do {
                try await changeServer("/guilds/\(guildID)/member-verification", body: [
                    "enabled": .bool(true),
                    "form_fields": .array([.object([
                        "field_type": .string("TERMS"), "label": .string("Read and agree to the server rules"),
                        "description": .null, "automations": .null,
                        "required": .bool(true), "values": .array(community.rules.map { .string($0) })
                    ])])
                ])
            } catch { unfinished.append(.screening) }
        }
        return unfinished
    }

    /// Returns the rules channel Discord made.
    private func enableCommunity(in guildID: GuildID, verification: ServerVerificationLevel) async throws -> ChannelID {
        let features = (cachedGuilds[guildID]?.features ?? []).union(["COMMUNITY"])
        let data = try await changeServer("/guilds/\(guildID)", body: [
            "features": .array(features.sorted().map { .string($0) }),
            "verification_level": .number(Double(verification.rawValue)),
            // Community servers must scan every member's media, and default to mentions only.
            "explicit_content_filter": .number(2),
            "default_message_notifications": .number(1),
            // An ID of 1 asks Discord to create the channel.
            "rules_channel_id": .string("1"),
            "public_updates_channel_id": .string("1")
        ])
        guard let id = try JSONDecoder().decode(GuildDTO.self, from: data).rulesChannelID.flatMap({ ChannelID($0) }) else {
            throw ServerInviteError.failed("Discord didn’t create a rules channel.")
        }
        return id
    }

    private static func welcomeChannel(_ id: String, _ description: String, emoji: String) -> JSONValue {
        .object([
            "channel_id": .string(id), "description": .string(description),
            "emoji_id": .null, "emoji_name": .string(emoji)
        ])
    }

    @discardableResult
    private func changeServer(_ path: String, method: String = "PATCH", body: [String: JSONValue]) async throws -> Data {
        let (data, response) = try await perform(path, method: method, query: [], body: body, maximumAttempts: 1)
        try checkInviteResponse(data, response)
        return data
    }
}
