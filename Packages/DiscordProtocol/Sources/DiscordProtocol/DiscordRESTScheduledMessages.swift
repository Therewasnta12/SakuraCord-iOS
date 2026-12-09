import Foundation
import SakuraCordModels

/// Scheduled messages, as the official client sends them (web build 670026).
/// Discord sends no Gateway event for these; the list is read when shown.
public extension DiscordRESTProvider {
    func scheduledMessages() async throws -> [ScheduledMessage] {
        let payload: [ScheduledMessageDTO] = try await request("/users/@me/scheduled-messages")
        return payload.map(\.domain).sorted { $0.sendAt < $1.sendAt }
    }

    func scheduleMessage(_ content: String, in channelID: ChannelID, replyTo: MessageID?, at date: Date) async throws -> ScheduledMessage {
        try requireGuildCommunication(in: channelID)
        var body: [String: JSONValue] = [
            "channel_id": .string(channelID.description),
            "content": .string(content),
            "scheduled_timestamp": .string(DiscordDate.format(date)),
            "flags": .number(0),
        ]
        if let replyTo {
            body["message_reference"] = .object([
                "channel_id": .string(channelID.description),
                "message_id": .string(replyTo.description),
            ])
        }
        let dto: ScheduledMessageDTO = try await request(
            "/users/@me/scheduled-messages", method: "POST", body: body, mapFailure: Self.scheduledMessageFailure
        )
        return dto.domain
    }

    /// The posted message arrives through the Gateway, usually before this returns.
    func sendScheduledMessageNow(_ id: ScheduledMessageID) async throws {
        try await requestEmpty("/users/@me/scheduled-messages/\(id)/send", method: "POST")
    }

    func cancelScheduledMessage(_ id: ScheduledMessageID) async throws {
        try await requestEmpty("/users/@me/scheduled-messages/\(id)", method: "DELETE")
    }
}

extension DiscordRESTProvider {
    /// Discord's own reasons, which the official client shows after its failure title.
    nonisolated static func scheduledMessageFailure(status: Int, code: Int?) -> (any Error)? {
        switch code {
        case 640_001: ChatProviderError.invalidRequest("Message cannot be scheduled for the past")
        case 640_002: ChatProviderError.invalidRequest("Message cannot be scheduled that far in the future")
        case 640_003: ChatProviderError.invalidRequest("You have too many scheduled messages.")
        case 640_004: ChatProviderError.invalidRequest("Message must be scheduled further in the future")
        default: nil
        }
    }
}

private struct ScheduledMessageDTO: Decodable {
    struct CreateArguments: Decodable {
        var channelID: ChannelID
        var content: String?
        var flags: UInt64?
        var messageReference: ScheduledMessageReferenceDTO?

        enum CodingKeys: String, CodingKey {
            case channelID = "channel_id"
            case content, flags
            case messageReference = "message_reference"
        }
    }

    struct Upload: Decodable {}

    var id: ScheduledMessageID
    var createArgs: CreateArguments
    var sendAtTimestamp: DiscordTimestampDTO
    var state: Int?
    var attachmentUploads: [Upload]?

    var domain: ScheduledMessage {
        ScheduledMessage(
            id: id,
            channelID: createArgs.channelID,
            sendAt: sendAtTimestamp.date,
            content: createArgs.content ?? "",
            flags: MessageFlags(rawValue: createArgs.flags ?? 0),
            replyTo: createArgs.messageReference?.messageID,
            state: state.flatMap(ScheduledMessage.State.init(rawValue:)) ?? .sendFailed,
            attachmentCount: attachmentUploads?.count ?? 0
        )
    }

    enum CodingKeys: String, CodingKey {
        case id = "scheduled_message_id"
        case createArgs = "create_args"
        case sendAtTimestamp = "send_at_timestamp"
        case state
        case attachmentUploads = "attachment_uploads"
    }
}

private struct ScheduledMessageReferenceDTO: Decodable {
    var messageID: MessageID?
    enum CodingKeys: String, CodingKey { case messageID = "message_id" }
}
