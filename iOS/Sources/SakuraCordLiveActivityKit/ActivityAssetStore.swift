import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Images Live Activities draw, kept in the App Group container because widgets cannot load remote images.
public enum ActivityAssetStore {
    public static var directory: URL {
        LiveActivityAppGroup.containerURL.appending(path: "LiveActivityAssets", directoryHint: .isDirectory)
    }

    public static func url(for file: String) -> URL { directory.appending(path: file) }

    /// Downloads `remote`, scales it to at most 128 pixels square and stores it as `file`. Returns the file name, or nil if it failed.
    public static func store(_ remote: URL?, as file: String) async -> String? {
        guard let remote else { return nil }
        if FileManager.default.fileExists(atPath: url(for: file).path()) { return file }
        // An activity shows a still picture, and an animated WebP (any Nitro avatar) may not decode to a thumbnail.
        var components = URLComponents(url: remote, resolvingAgainstBaseURL: false)
        let items = components?.queryItems?.map { $0.name == "animated" ? URLQueryItem(name: "animated", value: "false") : $0 }
        components?.queryItems = items
        guard let (data, _) = try? await URLSession.shared.data(from: components?.url ?? remote),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 128,
                  kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary)
        else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url(for: file) as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? file : nil
    }

    public static func remove(_ files: some Sequence<String?>) {
        for file in files.compactMap(\.self) { try? FileManager.default.removeItem(at: url(for: file)) }
    }
}
