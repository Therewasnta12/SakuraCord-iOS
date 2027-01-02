@testable import SakuraCordCore
import PhotosUI
import SwiftUI
import UIKit

/// The user's own icon, saved for the built-in signer to add to the app the next time it installs one.
enum PadCustomIcon {
    static let name = "Custom"
    static let directory = URL.applicationSupportDirectory.appending(path: "CustomIcon")
    private static func file(_ scale: Int) -> URL { directory.appending(path: "CustomIcon60x60@\(scale)x.png") }

    static var isSaved: Bool { [2, 3].allSatisfy { FileManager.default.fileExists(atPath: file($0).path) } }
    static var saved: Data? { isSaved ? try? Data(contentsOf: file(3)) : nil }
    static var installed: Data? {
        Bundle.main.url(forResource: "CustomIcon60x60@3x", withExtension: "png").flatMap { try? Data(contentsOf: $0) }
    }

    /// Saves the centre square of `image` at the two sizes the Home Screen uses.
    static func save(_ image: UIImage) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        for scale in [2, 3] {
            let side = CGFloat(60 * scale)
            let fill = side / min(image.size.width, image.size.height)
            let size = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            let data = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
                image.draw(in: CGRect(origin: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), size: size))
            }
            try data.write(to: file(scale), options: .atomic)
        }
    }

    static func remove() throws {
        try FileManager.default.removeItem(at: directory)
    }
}

/// Asks once, on open, whether to use the New Year icon.
struct PadNewYearSplash: ViewModifier {
    private static let key = "askedNewYearIcon"
    @State private var shown = !UserDefaults.standard.bool(forKey: key)
    @State private var failure: String?

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $shown) {
            VStack(spacing: 16) {
                Spacer()
                Image("SakuraCord New Year Preview", bundle: .main)
                    .resizable()
                    .frame(width: 120, height: 120)
                    .clipShape(.rect(cornerRadius: 27, style: .continuous))
                    .accessibilityHidden(true)
                Text("Happy 2027!").font(.largeTitle.bold())
                Text("Do you want the new 2027 New Year icon?").multilineTextAlignment(.center)
                if let failure { Text(failure).foregroundStyle(.red) }
                Spacer()
                Button { choose(newYear: true) } label: {
                    Text("Use New Year Icon").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button("Keep My Icon") { choose(newYear: false) }
            }
            .controlSize(.large)
            .padding(24)
        }
    }

    private func choose(newYear: Bool) {
        Task {
            // New Year is the default icon, so keeping the old default means picking Nightly.
            let name = newYear ? nil : UIApplication.shared.alternateIconName ?? "SakuraCord Nightly"
            do {
                if name != UIApplication.shared.alternateIconName {
                    try await UIApplication.shared.setAlternateIconName(name)
                }
                UserDefaults.standard.set(true, forKey: Self.key)
                shown = false
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Switches between the icons in the app, and picks the user's own.
struct PadAppIconSection: View {
    private static let defaultName = "SakuraCord New Year"
    // The asset compiler lists every alternate icon here, so adding one needs no code.
    private static let alternates: [String] = {
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        return (icons?["CFBundleAlternateIcons"] as? [String: Any])?.keys.sorted() ?? []
    }()

    @State private var selected = UIApplication.shared.alternateIconName
    @State private var failure: String?
    @State private var selection: PhotosPickerItem?
    @State private var saved = PadCustomIcon.saved

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons, !Self.alternates.isEmpty {
            Section {
                row(nil).padSettingsAnchor(.padAppIcon)
                ForEach(Self.alternates, id: \.self) { row($0) }
                PhotosPicker(selection: $selection, matching: .images) { [saved] in
                    HStack(spacing: 12) {
                        if let saved, let image = UIImage(data: saved) {
                            Image(uiImage: image)
                                .resizable()
                                .frame(width: 44, height: 44)
                                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                                .accessibilityHidden(true)
                        }
                        Text(saved == nil ? "Choose Your Own Icon" : "Change Your Icon")
                    }
                }
                .task(id: selection) { await saveCustom() }
                if saved != nil {
                    Button("Remove Your Icon", role: .destructive) { Task { await removeCustom() } }
                }
            } header: {
                Text("App Icon")
            } footer: {
                if let failure {
                    Text(failure)
                } else if let saved, saved != PadCustomIcon.installed {
                    Text("Your icon is saved. Re-sign the app in Update and Sign, then choose Custom here. This needs the built-in signer set up.")
                }
            }
        }
    }

    private func saveCustom() async {
        guard let selection else { return }
        do {
            guard let data = try await selection.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try PadCustomIcon.save(image)
            saved = PadCustomIcon.saved
            failure = nil
        } catch {
            guard !Task.isCancelled else { return }
            failure = "That photo couldn’t be used. Try another one."
        }
    }

    private func removeCustom() async {
        do {
            if selected == PadCustomIcon.name {
                try await UIApplication.shared.setAlternateIconName(nil)
                selected = nil
            }
            try PadCustomIcon.remove()
            saved = nil
            selection = nil
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func preview(_ name: String?) -> Image {
        // The custom icon is a plain file in the app, with no preview in the asset catalog.
        if name == PadCustomIcon.name, let image = UIImage(named: "CustomIcon60x60") { return Image(uiImage: image) }
        return Image("\(name ?? Self.defaultName) Preview", bundle: .main)
    }

    private func row(_ name: String?) -> some View {
        Button {
            Task {
                do {
                    try await UIApplication.shared.setAlternateIconName(name)
                    selected = name
                    failure = nil
                } catch {
                    failure = error.localizedDescription
                }
            }
        } label: {
            HStack(spacing: 12) {
                preview(name)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(verbatim: name ?? "Default")
                Spacer()
                if selected == name { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == name ? .isSelected : [])
    }
}
