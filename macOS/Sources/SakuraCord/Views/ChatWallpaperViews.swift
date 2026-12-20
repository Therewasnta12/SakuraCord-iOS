import AppKit
import PhotosUI
import SakuraCordModels
import SwiftUI

/// The wallpaper chosen for a conversation, behind its transparent content.
struct ChatWallpaperLayer: View {
    let model: AppModel
    let channelID: ChannelID

    var body: some View {
        if let wallpaper = model.chatWallpaperSettings.resolvedWallpaper(for: channelID) {
            ChatWallpaperBackground(wallpaper: wallpaper, appearance: model.chatWallpaperSettings.resolvedAppearance(for: channelID))
        }
    }
}

/// Fills the space behind a conversation's transparent timeline.
struct ChatWallpaperBackground: View {
    let wallpaper: ChatWallpaper
    let appearance: ChatWallpaperAppearance

    var body: some View {
        Group {
            switch wallpaper {
            case .plain:
                Color.clear
            case let .photo(name):
                ChatWallpaperPhoto(name: name)
            }
        }
        .blur(radius: appearance.blur * 40, opaque: true)
        // Keeps message text legible over bright wallpapers.
        .overlay(.background.opacity(appearance.tint))
        // A photo filled past its frame still takes touches there; it must not cover what lies beside the chat.
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Decoded wallpapers, so a chat that appears paints its wallpaper in its first frame rather than after a file read.
@MainActor private var decodedWallpapers: [String: NSImage] = [:]

struct ChatWallpaperPhoto: View {
    let name: String
    @State private var image: NSImage?

    init(name: String) {
        self.name = name
        _image = State(initialValue: decodedWallpapers[name])
    }

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: name) {
                if let cached = decodedWallpapers[name] { image = cached; return }
                let url = ChatWallpaperStorage.url(for: name)
                let data = await Task.detached { try? Data(contentsOf: url) }.value
                image = data.flatMap(NSImage.init(data:))
                decodedWallpapers[name] = image
            }
    }
}

/// Choices for one chat's wallpaper, shown inline in menus with checkmarks.
struct ChatWallpaperPicker: View {
    let model: AppModel
    let channelID: ChannelID

    var body: some View {
        let current = model.chatWallpaperSettings.channelWallpapers[channelID]
        Picker(
            "Chat Wallpaper",
            selection: Binding(
                get: { current },
                set: { model.setChatWallpaper($0, for: channelID) }
            )
        ) {
            Text("Use Default", bundle: #bundle).tag(ChatWallpaper?.none)
            ChatWallpaperChoices(photo: model.chatWallpaperSettings.photo)
        }
        .pickerStyle(.inline)
        Button("Add Wallpaper…", systemImage: "plus") { model.chooseChatWallpaperPhoto(for: channelID) }
    }
}

/// One chat's tint and blur, offered when appearance is not synced.
struct ChatWallpaperAppearancePicker: View {
    let model: AppModel
    let channelID: ChannelID

    var body: some View {
        let current = model.chatWallpaperSettings.resolvedAppearance(for: channelID)
        let hasOverride = model.chatWallpaperSettings.channelAppearances[channelID] != nil
        Picker("Tint", selection: Binding(
            get: { current.tint },
            set: { model.setChatWallpaperAppearance(ChatWallpaperAppearance(tint: $0, blur: current.blur), for: channelID) }
        )) {
            ForEach(ChatWallpaperAppearance.levels, id: \.self) { Text($0, format: .percent) }
        }
        // Blur acts on the photo, so the theme's clear background has nothing to soften.
        if case .photo? = model.chatWallpaperSettings.resolvedWallpaper(for: channelID) {
            Picker("Blur", selection: Binding(
                get: { current.blur },
                set: { model.setChatWallpaperAppearance(ChatWallpaperAppearance(tint: current.tint, blur: $0), for: channelID) }
            )) {
                ForEach(ChatWallpaperAppearance.levels, id: \.self) { Text($0, format: .percent) }
            }
        }
        if hasOverride {
            Button("Use Default Tint and Blur") { model.setChatWallpaperAppearance(nil, for: channelID) }
        }
    }
}

/// The wallpapers a picker offers; tags are optional so they also match a
/// picker whose nil selection means "use the default".
struct ChatWallpaperChoices: View {
    /// The photo set in Appearance; Photo shows the theme until there is one.
    let photo: String?

    var body: some View {
        Text("Theme", bundle: #bundle).tag(ChatWallpaper?.some(.plain))
        Text("Photo", bundle: #bundle).tag(ChatWallpaper?.some(.photo(photo ?? "")))
    }
}

/// The chat toolbar's wallpaper button.
struct ChatWallpaperToolbarMenu: View {
    let model: AppModel
    let channelID: ChannelID

    var body: some View {
        Menu {
            if !model.chatWallpaperSettings.syncsWallpaper {
                ChatWallpaperPicker(model: model, channelID: channelID)
            }
            if !model.chatWallpaperSettings.syncsAppearance {
                ChatWallpaperAppearancePicker(model: model, channelID: channelID)
            }
        } label: {
            Label("Chat Wallpaper", systemImage: "photo.on.rectangle")
        }
        .help("Chat Wallpaper")
    }
}

extension View {
    /// Presents Photos and passes the stored photo to `apply`.
    func chatWallpaperPhotoImport(
        model: AppModel,
        isPresented: Binding<Bool>,
        apply: @escaping (ChatWallpaper) -> Void
    ) -> some View {
        modifier(ChatWallpaperPhotoImport(model: model, isPresented: isPresented, apply: apply))
    }
}

private struct ChatWallpaperPhotoImport: ViewModifier {
    let model: AppModel
    @Binding var isPresented: Bool
    let apply: (ChatWallpaper) -> Void
    @State private var selection: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $selection, matching: .images)
            .onChange(of: selection) { _, item in
                guard let item else { return }
                selection = nil
                Task { await importPhoto(item) }
            }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let file = try await item.loadTransferable(type: PickedWallpaperFile.self),
                  NSImage(data: file.data) != nil
            else { throw CocoaError(.fileReadCorruptFile) }
            apply(.photo(try ChatWallpaperStorage.save(file.data, title: file.title)))
        } catch {
            model.errorMessage = String(localized: "Couldn’t use that photo as a wallpaper. Please try another.", bundle: #bundle)
        }
    }
}

/// A picked image with the name of the file it came from.
private struct PickedWallpaperFile: Transferable {
    let data: Data
    let title: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            Self(data: try Data(contentsOf: received.file), title: received.file.deletingPathExtension().lastPathComponent)
        }
    }
}
