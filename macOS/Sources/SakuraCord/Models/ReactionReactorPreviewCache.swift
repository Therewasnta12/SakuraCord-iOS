import Foundation
import SakuraCordModels

/// Who-reacted previews per account, so a relaunch shows reactor avatars from
/// the first draw instead of refetching each reaction after it. Disposable: a
/// missing or unreadable file just means the previews load as they always did.
nonisolated enum ReactionReactorPreviewCache {
    struct Entry: Codable, Sendable {
        var channelID: ChannelID
        var messageID: MessageID
        var reactionID: String
        var count: Int
        var reactors: [ReactionReactor]
    }

    static func load(accountID: String) -> [Entry] {
        guard let url = url(accountID: accountID),
              let data = try? Data(contentsOf: url)
        else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    static func save(_ entries: [Entry], accountID: String) {
        guard let url = url(accountID: accountID) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }

    static func remove(accountID: String) {
        guard let url = url(accountID: accountID) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func url(accountID: String) -> URL? {
        let safeID = accountID.replacingOccurrences(
            of: #"[^A-Za-z0-9_.-]"#, with: "-", options: .regularExpression
        )
        guard !safeID.isEmpty, safeID != ".", safeID != ".." else { return nil }
        return URL.cachesDirectory.appending(
            path: "dev.sakuracord.SakuraCord/ReactionReactorPreviews/\(safeID).json",
            directoryHint: .notDirectory
        )
    }
}
