import Foundation
import SakuraCordModels

// Official mobile 360.11: `saveAccountChanges` sends `typing_indicator_style`, null to reset.
public extension DiscordRESTProvider {
    func typingStyle() async throws -> TypingStyle? {
        guard currentUser != nil else { throw ChatProviderError.unauthenticated }
        let response: TypingStyleCarrierDTO = try await request("/users/@me")
        return response.domain
    }

    func updateTypingStyle(_ style: TypingStyle?) async throws -> TypingStyle? {
        guard currentUser != nil else { throw ChatProviderError.unauthenticated }
        let value: JSONValue = style.map { style in
            .object([
                "emojis": .array(style.emojis.map { emoji in
                    .object(emoji.id.map { ["custom_emoji_id": .string($0)] } ?? ["unicode_emoji": .string(emoji.name)])
                }),
                "animation": .number(Double(style.animation.rawValue)),
                "typing_suggestion": .number(Double(style.suggestion)),
            ])
        } ?? .null
        let response: TypingStyleCarrierDTO = try await request(
            "/users/@me", method: "PATCH", body: ["typing_indicator_style": value]
        )
        return response.domain
    }
}
