@testable import SakuraCordCore
import SwiftUI

/// The phone's Settings list: titled groups of pages, each with a line saying what it holds.
enum PadSettingsLayout {
    struct Group {
        let title: LocalizedStringKey
        let pages: [SettingsPageMetadata]
    }

    private static let groups: [(LocalizedStringKey, [SettingsPageID])] = [
        ("Appearance", [.appearance, .interface, .accessibility]),
        ("Chats & Activity", [.features, .notifications, .voiceVideo, .liveActivities, .appIntents]),
        ("Privacy & Data", [.privacySafety, .contentSocial, .storageDownloads]),
        ("SakuraCord", [.softwareUpdates, .experimental, .extensions, .importExport, .diagnostics, .about]),
    ]

    /// Account pages sit under the account card. A page no group names yet still shows, in a last one.
    static func sections(of catalog: SettingsCatalog) -> [Group] {
        let listed = Set(groups.flatMap(\.1))
        let hidden: Set<SettingsPageID> = [.keyboardShortcuts, .general]
        let unlisted = catalog.pages.filter { $0.group != .account && !hidden.contains($0.id) && !listed.contains($0.id) }
        return (groups.map { title, ids in
            Group(title: title, pages: ids.compactMap { id in catalog.pages.first { $0.id == id } })
        } + [Group(title: "More", pages: unlisted)])
            .filter { !$0.pages.isEmpty }
    }

    static func subtitle(_ page: SettingsPageID) -> LocalizedStringKey? {
        switch page {
        case .appearance: "Theme, colours, app icon, navigation"
        case .interface: "Messages, input bar, time, wallpaper"
        case .accessibility: "Motion, readability, VoiceOver"
        case .features: "Typing, media, translation, channels"
        case .notifications: "Alerts, sounds, what notifies you"
        case .voiceVideo: "Microphone, camera, screen share"
        case .liveActivities: "Dynamic Island and Lock Screen"
        case .appIntents: "Siri and Shortcuts"
        case .privacySafety: "Blocking, uploads, links"
        case .contentSocial: "Filters and activity sharing"
        case .storageDownloads: "Cache, downloads, GPU drawing"
        case .softwareUpdates: "Updates and app signing"
        case .experimental: "Features still in beta"
        default: nil
        }
    }
}
