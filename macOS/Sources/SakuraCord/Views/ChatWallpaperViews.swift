import AppKit
import PhotosUI
import SakuraCordModels
import SwiftUI

/// Fills the space behind a conversation's transparent timeline.
struct ChatWallpaperBackground: View {
    let wallpaper: ChatWallpaper
    let tint: Double

    var body: some View {
        Group {
            switch wallpaper {
            case .plain:
                Color.clear
            case let .preset(preset):
                LinearGradient(colors: preset.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            case let .photo(name):
                ChatWallpaperPhoto(name: name)
            }
        }
        // Keeps message text legible over bright wallpapers.
        .overlay(.background.opacity(tint))
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct ChatWallpaperPhoto: View {
    let name: String
    @State private var image: NSImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: name) {
                let url = ChatWallpaperStorage.url(for: name)
                let data = await Task.detached { try? Data(contentsOf: url) }.value
                image = data.flatMap(NSImage.init(data:))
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
            ChatWallpaperChoices(current: current)
        }
        .pickerStyle(.inline)
    }
}

/// The wallpapers a picker offers; tags are optional so they also match a
/// picker whose nil selection means "use the default".
struct ChatWallpaperChoices: View {
    let current: ChatWallpaper?

    var body: some View {
        Text("None", bundle: #bundle).tag(ChatWallpaper?.some(.plain))
        ForEach(ChatWallpaperPreset.allCases) { preset in
            Text(preset.title).tag(ChatWallpaper?.some(.preset(preset)))
        }
        if case let .photo(name) = current {
            Text(ChatWallpaperStorage.title(of: name) ?? String(localized: "Photo", bundle: #bundle)).tag(current)
        }
    }
}

/// The chat toolbar's wallpaper button.
struct ChatWallpaperToolbarMenu: View {
    let model: AppModel
    let channelID: ChannelID

    var body: some View {
        Menu {
            ChatWallpaperPicker(model: model, channelID: channelID)
            Divider()
            Button("Choose Photo…") { model.isChoosingChatWallpaperPhoto = true }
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
