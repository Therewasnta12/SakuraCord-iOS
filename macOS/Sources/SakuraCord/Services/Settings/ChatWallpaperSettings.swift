import Foundation
import SakuraCordModels
import SwiftUI

nonisolated enum ChatWallpaperPreset: String, CaseIterable, Identifiable, Sendable {
    case sakura
    case dusk
    case ocean
    case forest
    case midnight

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .sakura: LocalizedStringResource("Sakura", bundle: #bundle)
        case .dusk: LocalizedStringResource("Dusk", bundle: #bundle)
        case .ocean: LocalizedStringResource("Ocean", bundle: #bundle)
        case .forest: LocalizedStringResource("Forest", bundle: #bundle)
        case .midnight: LocalizedStringResource("Midnight", bundle: #bundle)
        }
    }

    var colors: [Color] {
        switch self {
        case .sakura: [Color(red: 0.98, green: 0.72, blue: 0.82), Color(red: 0.85, green: 0.34, blue: 0.55)]
        case .dusk: [Color(red: 0.42, green: 0.30, blue: 0.72), Color(red: 0.96, green: 0.55, blue: 0.40)]
        case .ocean: [Color(red: 0.16, green: 0.45, blue: 0.80), Color(red: 0.25, green: 0.80, blue: 0.78)]
        case .forest: [Color(red: 0.13, green: 0.42, blue: 0.30), Color(red: 0.60, green: 0.78, blue: 0.45)]
        case .midnight: [Color(red: 0.05, green: 0.07, blue: 0.18), Color(red: 0.22, green: 0.18, blue: 0.42)]
        }
    }
}

nonisolated enum ChatWallpaper: Hashable, Sendable {
    case plain
    case preset(ChatWallpaperPreset)
    /// A file name inside `ChatWallpaperStorage.directory`.
    case photo(String)

    init?(storageValue: String) {
        if storageValue == "none" {
            self = .plain
        } else if let name = storageValue.wallpaperSuffix(after: "preset:") {
            guard let preset = ChatWallpaperPreset(rawValue: name) else { return nil }
            self = .preset(preset)
        } else if let name = storageValue.wallpaperSuffix(after: "photo:"), !name.contains("/") {
            self = .photo(name)
        } else {
            return nil
        }
    }

    var storageValue: String {
        switch self {
        case .plain: "none"
        case let .preset(preset): "preset:\(preset.rawValue)"
        case let .photo(name): "photo:\(name)"
        }
    }
}

private extension String {
    nonisolated func wallpaperSuffix(after prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}

nonisolated struct ChatWallpaperSettingsSnapshot: Equatable, Sendable {
    static let defaults = Self()

    var isEnabled = false
    var wallpaper: ChatWallpaper = .preset(.sakura)
    var channelWallpapers: [ChannelID: ChatWallpaper] = [:]
    /// How strongly the window background washes over a wallpaper.
    var tint = 0.2
    /// A photo the app's theme background shows instead of its gradient.
    var themePhoto: String?

    static let tintRange = 0.0...0.8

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
        var value = ChatWallpaperSettingsSnapshot.defaults
        if case let .bool(isEnabled) = preferences.value(for: .chatWallpaperEnabled) {
            value.isEnabled = isEnabled
        }
        if case let .string(stored) = preferences.value(for: .chatWallpaper),
           let wallpaper = ChatWallpaper(storageValue: stored)
        {
            value.wallpaper = wallpaper
        }
        if case let .double(tint) = preferences.value(for: .chatWallpaperTint) {
            value.tint = tint
        }
        if case let .string(stored) = preferences.value(for: .themeBackgroundPhoto),
           case let .photo(name)? = ChatWallpaper(storageValue: stored)
        {
            value.themePhoto = name
        }
        if case let .strings(entries) = preferences.value(for: .chatWallpaperOverrides) {
            for entry in entries {
                let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2,
                      let rawID = UInt64(parts[0]),
                      let wallpaper = ChatWallpaper(storageValue: parts[1])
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
        preferences.set(.string(value.themePhoto.map { ChatWallpaper.photo($0).storageValue } ?? ""), for: .themeBackgroundPhoto)
    }
}

@MainActor
extension AppModel {
    func applyChatWallpaperSettings(_ proposedValue: ChatWallpaperSettingsSnapshot) {
        guard proposedValue != chatWallpaperSettings else { return }
        chatWallpaperSettings = proposedValue
        ChatWallpaperSettingsStore.shared.save(proposedValue)
        SakuraCordThemeStore.shared.backgroundPhoto = proposedValue.themePhoto
        var photos = Set(proposedValue.themePhoto.map { [$0] } ?? [])
        for wallpaper in [proposedValue.wallpaper] + proposedValue.channelWallpapers.values {
            if case let .photo(name) = wallpaper { photos.insert(name) }
        }
        ChatWallpaperStorage.removeUnused(keeping: photos)
    }

    /// Sets one chat's wallpaper; nil returns the chat to the default wallpaper.
    func setChatWallpaper(_ wallpaper: ChatWallpaper?, for channelID: ChannelID) {
        var value = chatWallpaperSettings
        value.channelWallpapers[channelID] = wallpaper
        applyChatWallpaperSettings(value)
    }
}
