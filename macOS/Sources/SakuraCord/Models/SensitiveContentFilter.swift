import SakuraCordModels

nonisolated enum SensitiveContentMode: String, CaseIterable, Sendable {
    case off, blur, hide
}

nonisolated struct SensitiveContentFilters: Equatable, Sendable {
    struct Category: Equatable, Sendable {
        var friends = SensitiveContentMode.blur
        var others = SensitiveContentMode.hide
        var servers = SensitiveContentMode.blur
    }

    var mature = Category()
    var graphic = Category()

    var storedValues: [String] {
        [mature, graphic].flatMap { [$0.friends, $0.others, $0.servers] }.map(\.rawValue)
    }

    init() {}

    init?(storedValues: [String]) {
        let modes = storedValues.compactMap(SensitiveContentMode.init)
        guard modes.count == 6 else { return nil }
        mature = Category(friends: modes[0], others: modes[1], servers: modes[2])
        graphic = Category(friends: modes[3], others: modes[4], servers: modes[5])
    }
}

/// Content-scan bits Discord sets on flagged media.
nonisolated extension AttachmentFlags {
    static let explicitContent = Self(rawValue: 1 << 4)
    static let goreContent = Self(rawValue: 1 << 6)
    static let selfHarmContent = Self(rawValue: 1 << 7)
    static let sensitive: Self = [explicitContent, goreContent, selfHarmContent]
}

nonisolated private extension Message {
    var hasSensitiveMedia: Bool {
        (attachments + (forwardedSnapshot?.attachments ?? []))
            .contains { !$0.flags.isDisjoint(with: .sensitive) }
    }
}

@MainActor
extension AppModel {
    /// Teen accounts cannot turn the filters off or change the server one, as in Discord.
    var restrictsSensitiveContent: Bool {
        currentUser?.allowsAdultContent == false
    }

    /// Changes only what is displayed: stored messages keep their media.
    func applyingSensitiveContentFilters(
        to rows: [MessageRowPresentation]
    ) -> [MessageRowPresentation] {
        guard rows.contains(where: { $0.message.hasSensitiveMedia }) else { return rows }
        return rows.map { row in
            row.message.hasSensitiveMedia
                ? row.replacingMessage(applyingSensitiveContentFilters(to: row.message))
                : row
        }
    }

    func applyingSensitiveContentFilters(to original: Message) -> Message {
        guard original.hasSensitiveMedia, original.author.id != currentUser?.id else { return original }
        let filters = privacySafetySettings.sensitiveContent
        let source = sensitiveContentSource(of: original)
        var message = original
        var hidesMedia = false
        func filtered(_ attachments: [Attachment]) -> [Attachment] {
            attachments.compactMap { attachment in
                var attachment = attachment
                switch sensitiveContentMode(for: attachment.flags, source: source, filters: filters) {
                case .off: break
                case .blur: attachment.isSpoiler = true
                case .hide:
                    hidesMedia = true
                    return nil
                }
                return attachment
            }
        }
        message.attachments = filtered(message.attachments)
        if let snapshot = message.forwardedSnapshot {
            message.forwardedSnapshot?.attachments = filtered(snapshot.attachments)
        }
        if hidesMedia {
            message.content += (message.content.isEmpty ? "" : "\n") + "-# Sensitive media hidden"
        }
        return message
    }

    private func sensitiveContentSource(
        of message: Message
    ) -> KeyPath<SensitiveContentFilters.Category, SensitiveContentMode> {
        // Every direct message channel is in the snapshot, so anything else is a server's.
        guard let channel = snapshot?.channels.first(where: { $0.id == message.channelID }),
              channel.guildID == nil
        else { return \.servers }
        return isFriend(message.author.id) ? \.friends : \.others
    }

    private func sensitiveContentMode(
        for flags: AttachmentFlags,
        source: KeyPath<SensitiveContentFilters.Category, SensitiveContentMode>,
        filters: SensitiveContentFilters
    ) -> SensitiveContentMode {
        var modes: [SensitiveContentMode] = []
        if flags.contains(.explicitContent) { modes.append(filters.mature[keyPath: source]) }
        if !flags.isDisjoint(with: [.goreContent, .selfHarmContent]) { modes.append(filters.graphic[keyPath: source]) }
        guard !modes.isEmpty else { return .off }
        if restrictsSensitiveContent, source == \.servers { return .blur }
        if modes.contains(.hide) { return .hide }
        return restrictsSensitiveContent || modes.contains(.blur) ? .blur : .off
    }
}
