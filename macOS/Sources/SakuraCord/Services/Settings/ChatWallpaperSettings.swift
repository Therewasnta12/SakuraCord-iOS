import AppKit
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
    /// When true every chat shows the default wallpaper; otherwise chats may choose their own.
    var syncsWallpaper = false
    /// How strongly the window background washes over a wallpaper.
    var tint = 0.2
    var blur = 0.0
    /// When true every chat uses the default tint and blur; otherwise chats may override them.
    var syncsAppearance = true
    var channelAppearances: [ChannelID: ChatWallpaperAppearance] = [:]
    /// The photo every wallpaper set to Photo shows; chosen in Appearance.
    var photo: String?

    static let tintRange = 0.0...0.8

    /// Every stored photo a setting refers to.
    var photos: Set<String> {
        var names = Set(photo.map { [$0] } ?? [])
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
        let value = syncsWallpaper ? wallpaper : channelWallpapers[channelID] ?? wallpaper
        // Photo chosen before any photo was set shows the theme.
        return value == .plain || value == .photo("") ? nil : value
    }

    /// Sets the one photo, which becomes the default wallpaper; chats set to Photo follow it, and return to the theme when it is removed.
    mutating func setPhoto(_ name: String?) {
        photo = name
        if let name { wallpaper = .photo(name) }
        func following(_ wallpaper: ChatWallpaper) -> ChatWallpaper {
            guard case .photo = wallpaper else { return wallpaper }
            return name.map(ChatWallpaper.photo) ?? .plain
        }
        wallpaper = following(wallpaper)
        channelWallpapers = channelWallpapers.mapValues(following)
    }
}

extension ChatWallpaperSettingsSnapshot {
    /// Light or dark text that reads on this chat's wallpaper after its tint, or nil without one.
    @MainActor
    func replyForeground(for channelID: ChannelID) -> NSColor? {
        guard case let .photo(name)? = resolvedWallpaper(for: channelID),
              let luminance = ChatWallpaperLuminance.average(of: name)
        else { return nil }
        // The tint blends toward the system background (white in light mode, black in dark).
        let background = ChatWallpaperLuminance.backgroundGray
        return luminance * (1 - tint) + background * tint > 0.5 ? .black : .white
    }
}

@MainActor
private enum ChatWallpaperLuminance {
    /// A nil entry remembers a photo that could not be read.
    private static var cache: [String: Double?] = [:]

    /// The window background the tint blends toward: white in light mode, black in dark.
    static var backgroundGray: Double {
        Double(NSColor.windowBackgroundColor.usingColorSpace(.genericGray)?.whiteComponent ?? 1)
    }

    /// Mean brightness 0...1 of a stored photo, read once per file.
    static func average(of name: String) -> Double? {
        if let cached = cache[name] { return cached }
        let value = measure(name)
        cache[name] = .some(value)
        return value
    }

    private static func measure(_ name: String) -> Double? {
        guard let image = NSImage(contentsOf: ChatWallpaperStorage.url(for: name)),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drew = pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            // Transparent areas show the window background, not black.
            context.setFillColor(gray: backgroundGray, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drew else { return nil }
        return (0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])) / 255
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
        if case let .bool(syncs) = preferences.value(for: .chatWallpaperSync) {
            value.syncsWallpaper = syncs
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
        if case let .string(stored) = preferences.value(for: .chatWallpaperPhoto),
           case let .photo(name)? = existing(stored)
        {
            value.photo = name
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
        preferences.set(.bool(value.syncsWallpaper), for: .chatWallpaperSync)
        preferences.set(.double(value.tint), for: .chatWallpaperTint)
        preferences.set(.double(value.blur), for: .chatWallpaperBlur)
        preferences.set(.bool(value.syncsAppearance), for: .chatWallpaperSyncAppearance)
        preferences.set(
            .strings(value.channelAppearances.map { "\($0.key.rawValue)=\($0.value.storageValue)" }.sorted()),
            for: .chatWallpaperAppearanceOverrides
        )
        preferences.set(.string(value.photo.map { ChatWallpaper.photo($0).storageValue } ?? ""), for: .chatWallpaperPhoto)
    }
}

@MainActor
extension AppModel {
    func applyChatWallpaperSettings(_ proposedValue: ChatWallpaperSettingsSnapshot) {
        guard proposedValue != chatWallpaperSettings else { return }
        var proposedValue = proposedValue
        // Turning on one wallpaper for every chat shares the photo this chat shows, which would otherwise stay in this chat alone.
        if proposedValue.syncsWallpaper, !chatWallpaperSettings.syncsWallpaper, proposedValue.wallpaper == .plain,
           let channelID = selectedChannel?.id, case let .photo(name)? = proposedValue.channelWallpapers[channelID]
        {
            proposedValue.wallpaper = .photo(name)
        }
        // Dragging the tint slider applies on every tick, so files are only checked when a photo changes.
        let photosChanged = proposedValue.photos != chatWallpaperSettings.photos
        chatWallpaperSettings = proposedValue
        ChatWallpaperSettingsStore.shared.save(proposedValue)
        if photosChanged { ChatWallpaperStorage.removeUnused(keeping: proposedValue.photos) }
    }

    /// Asks for an image, makes it the wallpaper photo, and shows it in this chat.
    func chooseChatWallpaperPhoto(for channelID: ChannelID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                guard NSImage(data: data) != nil else { throw CocoaError(.fileReadCorruptFile) }
                let name = try ChatWallpaperStorage.save(data, title: url.deletingPathExtension().lastPathComponent)
                guard let self else { return }
                var value = self.chatWallpaperSettings
                value.setPhoto(name)
                value.channelWallpapers[channelID] = .photo(name)
                self.applyChatWallpaperSettings(value)
            } catch {
                self?.errorMessage = String(localized: "Couldn’t use that photo as a wallpaper. Please try another.", bundle: #bundle)
            }
        }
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
