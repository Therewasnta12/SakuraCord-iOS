import Foundation
import SakuraCordModels

nonisolated enum ChatWallpaper: Hashable, Sendable {
    /// The theme's own background.
    case plain
    /// A file name inside `ChatWallpaperStorage.directory`.
    case photo(String)

    init?(storageValue: String) {
        if storageValue == "none" {
            self = .plain
        } else if storageValue.hasPrefix("photo:"), case let name = String(storageValue.dropFirst(6)), !name.contains("/") {
            self = .photo(name)
        } else {
            return nil
        }
    }

    var storageValue: String {
        switch self {
        case .plain: "none"
        case let .photo(name): "photo:\(name)"
        }
    }
}

/// How strongly a wallpaper is washed by the window background (`tint`) and softened (`blur`).
nonisolated struct ChatWallpaperAppearance: Equatable, Sendable {
    static let levels = [0.0, 0.25, 0.5, 0.75]

    var tint: Double
    var blur: Double

    init(tint: Double, blur: Double) {
        self.tint = tint
        self.blur = blur
    }

    init?(storageValue: String) {
        let parts = storageValue.split(separator: ",").map { Double($0) }
        guard parts.count == 2, let tint = parts[0], let blur = parts[1] else { return nil }
        self.init(tint: tint, blur: blur)
    }

    var storageValue: String { "\(tint),\(blur)" }
}

nonisolated struct ChatWallpaperSettingsSnapshot: Equatable, Sendable {
    static let defaults = Self()

    var isEnabled = false
    var wallpaper: ChatWallpaper = .plain
    var channelWallpapers: [ChannelID: ChatWallpaper] = [:]
    /// How strongly the window background washes over a wallpaper.
    var tint = 0.2
    var blur = 0.0
    /// When true every chat uses the default tint and blur; otherwise chats may override them.
    var syncsAppearance = true
    var channelAppearances: [ChannelID: ChatWallpaperAppearance] = [:]
    /// A photo the app's theme background shows instead of its gradient.
    var themePhoto: String?

    static let tintRange = 0.0...0.8

    /// Every stored photo a setting refers to.
    var photos: Set<String> {
        var names = Set(themePhoto.map { [$0] } ?? [])
        for wallpaper in [wallpaper] + channelWallpapers.values {
            if case let .photo(name) = wallpaper { names.insert(name) }
        }
        return names
    }

    func resolvedAppearance(for channelID: ChannelID) -> ChatWallpaperAppearance {
        let standard = ChatWallpaperAppearance(tint: tint, blur: blur)
        return syncsAppearance ? standard : channelAppearances[channelID] ?? standard
    }

    /// What the chat shows, or nil when wallpapers are off or the chat uses none.
    func resolvedWallpaper(for channelID: ChannelID) -> ChatWallpaper? {
        guard isEnabled else { return nil }
        let value = channelWallpapers[channelID] ?? wallpaper
        return value == .plain ? nil : value
    }
}

nonisolated enum ChatWallpaperStorage {
    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "SakuraCord/Wallpapers", directoryHint: .isDirectory)
    }

    static func url(for name: String) -> URL {
        directory.appending(path: name, directoryHint: .notDirectory)
    }

    /// Copies picked image data into app storage and returns its file name,
    /// which carries the picked file's own name after the identifier.
    static func save(_ data: Data, title: String) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString)_\(title).image"
        try data.write(to: url(for: name), options: .atomic)
        return name
    }

    /// The picked file's name, or nil for photos saved before names were kept.
    static func title(of name: String) -> String? {
        guard let separator = name.firstIndex(of: "_") else { return nil }
        return String(name[name.index(after: separator)...].dropLast(".image".count))
    }

    /// Deletes stored photos that no setting refers to any more.
    static func removeUnused(keeping used: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where !used.contains(name) {
            try? FileManager.default.removeItem(at: url(for: name))
        }
    }
}

@MainActor
final class ChatWallpaperSettingsStore {
    static let shared = ChatWallpaperSettingsStore()

    private let preferences: SettingsPreferenceStore

    init(preferences: SettingsPreferenceStore = .shared) {
        self.preferences = preferences
    }

    func load() -> ChatWallpaperSettingsSnapshot {
        // Imported settings can name photos that were never copied to this machine.
        func existing(_ raw: String) -> ChatWallpaper? {
            let wallpaper = ChatWallpaper(storageValue: raw)
            if case let .photo(name) = wallpaper,
               !FileManager.default.fileExists(atPath: ChatWallpaperStorage.url(for: name).path)
            {
                return nil
            }
            return wallpaper
        }
        var value = ChatWallpaperSettingsSnapshot.defaults
        if case let .bool(isEnabled) = preferences.value(for: .chatWallpaperEnabled) {
            value.isEnabled = isEnabled
        }
        if case let .string(stored) = preferences.value(for: .chatWallpaper),
           let wallpaper = existing(stored)
        {
            value.wallpaper = wallpaper
        }
        if case let .double(tint) = preferences.value(for: .chatWallpaperTint) {
            value.tint = tint
        }
        if case let .double(blur) = preferences.value(for: .chatWallpaperBlur) {
            value.blur = blur
        }
        if case let .bool(syncs) = preferences.value(for: .chatWallpaperSyncAppearance) {
            value.syncsAppearance = syncs
        }
        if case let .strings(entries) = preferences.value(for: .chatWallpaperAppearanceOverrides) {
            for entry in entries {
                let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2,
                      let rawID = UInt64(parts[0]),
                      let appearance = ChatWallpaperAppearance(storageValue: parts[1])
                else { continue }
                value.channelAppearances[ChannelID(rawValue: rawID)] = appearance
            }
        }
        if case let .string(stored) = preferences.value(for: .themeBackgroundPhoto),
           case let .photo(name)? = existing(stored)
        {
            value.themePhoto = name
        }
        if case let .strings(entries) = preferences.value(for: .chatWallpaperOverrides) {
            for entry in entries {
                let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2,
                      let rawID = UInt64(parts[0]),
                      let wallpaper = existing(parts[1])
                else { continue }
                value.channelWallpapers[ChannelID(rawValue: rawID)] = wallpaper
            }
        }
        return value
    }

    func save(_ value: ChatWallpaperSettingsSnapshot) {
        preferences.set(.bool(value.isEnabled), for: .chatWallpaperEnabled)
        preferences.set(.string(value.wallpaper.storageValue), for: .chatWallpaper)
        preferences.set(
            .strings(value.channelWallpapers.map { "\($0.key.rawValue)=\($0.value.storageValue)" }.sorted()),
            for: .chatWallpaperOverrides
        )
        preferences.set(.double(value.tint), for: .chatWallpaperTint)
        preferences.set(.double(value.blur), for: .chatWallpaperBlur)
        preferences.set(.bool(value.syncsAppearance), for: .chatWallpaperSyncAppearance)
        preferences.set(
            .strings(value.channelAppearances.map { "\($0.key.rawValue)=\($0.value.storageValue)" }.sorted()),
            for: .chatWallpaperAppearanceOverrides
        )
        preferences.set(.string(value.themePhoto.map { ChatWallpaper.photo($0).storageValue } ?? ""), for: .themeBackgroundPhoto)
    }
}

@MainActor
extension AppModel {
    func applyChatWallpaperSettings(_ proposedValue: ChatWallpaperSettingsSnapshot) {
        guard proposedValue != chatWallpaperSettings else { return }
        // Dragging the tint slider applies on every tick, so files are only checked when a photo changes.
        let photosChanged = proposedValue.photos != chatWallpaperSettings.photos
        chatWallpaperSettings = proposedValue
        ChatWallpaperSettingsStore.shared.save(proposedValue)
        SakuraCordThemeStore.shared.backgroundPhoto = proposedValue.themePhoto
        if photosChanged { ChatWallpaperStorage.removeUnused(keeping: proposedValue.photos) }
    }

    /// Sets one chat's wallpaper; nil returns the chat to the default wallpaper.
    func setChatWallpaper(_ wallpaper: ChatWallpaper?, for channelID: ChannelID) {
        var value = chatWallpaperSettings
        value.channelWallpapers[channelID] = wallpaper
        applyChatWallpaperSettings(value)
    }

    /// Sets one chat's tint and blur; nil returns the chat to the default appearance.
    func setChatWallpaperAppearance(_ appearance: ChatWallpaperAppearance?, for channelID: ChannelID) {
        var value = chatWallpaperSettings
        value.channelAppearances[channelID] = appearance
        applyChatWallpaperSettings(value)
    }
}
