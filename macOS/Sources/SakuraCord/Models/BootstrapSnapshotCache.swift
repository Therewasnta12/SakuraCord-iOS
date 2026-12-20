import Foundation
import SakuraCordModels

/// The last live bootstrap per account, so launch can show the workspace while
/// the Gateway's READY is still in flight. Disposable: any read failure,
/// including a schema change after an update, just means a normal launch.
nonisolated enum BootstrapSnapshotCache {
    static func load(accountID: String) -> BootstrapSnapshot? {
        guard let url = url(accountID: accountID),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(BootstrapSnapshot.self, from: data)
    }

    static func save(_ snapshot: BootstrapSnapshot, accountID: String) {
        guard let url = url(accountID: accountID) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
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
            path: "dev.sakuracord.SakuraCord/BootstrapSnapshot/\(safeID).json",
            directoryHint: .notDirectory
        )
    }
}
