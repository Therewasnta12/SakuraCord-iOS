@testable import SakuraCordCore
/// The phone's Settings list uses headerless clusters, like the system Settings app.
enum PadSettingsLayout {
    private static let clusters: [[SettingsPageID]] = [
        [.general, .softwareUpdates],
        [.interface, .appearance, .accessibility],
        [.notifications, .voiceVideo, .liveActivities, .appIntents],
        [.privacySafety, .contentSocial, .storageDownloads],
        [.features, .experimental, .extensions, .importExport],
        [.diagnostics, .about],
    ]

    /// Account pages sit under the account card. A page no cluster names yet still shows, in a last one.
    static func sections(of catalog: SettingsCatalog) -> [[SettingsPageMetadata]] {
        let listed = Set(clusters.joined())
        let unlisted = catalog.pages.filter { $0.group != .account && $0.id != .keyboardShortcuts && !listed.contains($0.id) }
        return (clusters.map { ids in ids.compactMap { id in catalog.pages.first { $0.id == id } } } + [unlisted])
            .filter { !$0.isEmpty }
    }
}
