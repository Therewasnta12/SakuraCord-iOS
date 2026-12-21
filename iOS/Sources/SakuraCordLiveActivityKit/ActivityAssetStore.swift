import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

/// Images Live Activities draw, kept in the App Group container because widgets cannot load remote images.
public enum ActivityAssetStore {
    public static var directory: URL {
        LiveActivityAppGroup.containerURL.appending(path: "LiveActivityAssets", directoryHint: .isDirectory)
    }

    public static func url(for file: String) -> URL { directory.appending(path: file) }

    /// Downloads `remote` and scales it to at most `pixels` square.
    private static func thumbnail(_ remote: URL, pixels: Int) async -> CGImage? {
        // An activity shows a still picture, and an animated WebP (any Nitro avatar) may not decode to a thumbnail.
        var components = URLComponents(url: remote, resolvingAgainstBaseURL: false)
        let items = components?.queryItems?.map { $0.name == "animated" ? URLQueryItem(name: "animated", value: "false") : $0 }
        components?.queryItems = items
        let data: Data
        do { data = try await URLSession.shared.data(from: components?.url ?? remote).0 } catch {
            Logger(subsystem: "dev.sakuracord.SakuraCordPad", category: "LiveActivities")
                .error("\(remote.absoluteString, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: pixels,
                  kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary)
        else { return nil }
        return image
    }

    /// Downloads `remote`, scales it to at most 128 pixels square and stores it as `file`. Returns the file name, or nil if it failed.
    public static func store(_ remote: URL?, as file: String) async -> String? {
        guard let remote else { return nil }
        if FileManager.default.fileExists(atPath: url(for: file).path()) { return file }
        guard let image = await thumbnail(remote, pixels: 128) else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url(for: file) as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? file : nil
    }

    /// A small JPEG of `remote` for an activity's attributes or state, or nil when it failed or would not leave the activity room under ActivityKit's 4 KB.
    /// The quality drops until the picture fits `maxBytes`.
    public static func compactIcon(_ remote: URL?, pixels: Int = 56, maxBytes: Int = 2_000) async -> Data? {
        guard let remote, let image = await thumbnail(remote, pixels: pixels) else { return nil }
        for quality in [0.5, 0.3, 0.15] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), data.length <= maxBytes { return data as Data }
        }
        return nil
    }

    public static func remove(_ files: some Sequence<String?>) {
        for file in files.compactMap(\.self) { try? FileManager.default.removeItem(at: url(for: file)) }
    }
}
