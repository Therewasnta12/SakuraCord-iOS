import AppKitShim
import SakuraCordModels
import UIKit

/// A text attachment can only hold a still image, so an animated emoji in the composer plays in a
/// canvas laid over its glyph while the attachment itself is drawn clear.
@MainActor
final class PadAnimatedEmojiOverlay {
    private var canvases: [Int: AnimatedImageCanvas] = [:]
    private var decoded: [String: DecodedAnimatedImage] = [:]
    private var loading: Set<String> = []
    private var editObserver: (any NSObjectProtocol)?
    // Held here so the edit observer captures only self; capturing the view itself is a data-race send under Swift 6.
    private weak var observedTextView: NSTextView?
    private static let clear = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }

    func sync(in textView: NSTextView) {
        // Typing and inserting change the storage without a layout pass of the view itself.
        if editObserver == nil {
            observedTextView = textView
            editObserver = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: textView.textStorage, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self, let textView = self.observedTextView { self.sync(in: textView) } }
            }
        }
        let storage = textView.textStorage
        let layoutManager = textView.layoutManager
        var live: Set<Int> = []
        storage.enumerateAttribute(.discordEmojiToken, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let token = value as? String, token.hasPrefix("<a:"),
                  let attachment = storage.attribute(.attachment, at: range.location, effectiveRange: nil) as? NSTextAttachment
            else { return }
            guard let image = decoded[token] else { load(token, in: textView); return }
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textView.textContainer)
            let canvas = canvases[range.location] ?? makeCanvas(at: range.location, in: textView)
            canvas.frame = box.offsetBy(dx: textView.textContainerInset.left, dy: textView.textContainerInset.top)
            canvas.display(image, animates: true, isLooping: true)
            live.insert(range.location)
            if attachment.image !== Self.clear {
                attachment.image = Self.clear
                layoutManager.invalidateDisplay(forCharacterRange: range)
            }
        }
        for (location, canvas) in canvases where !live.contains(location) {
            canvas.removeFromSuperview()
            canvases[location] = nil
        }
    }

    private func makeCanvas(at location: Int, in textView: NSTextView) -> AnimatedImageCanvas {
        let canvas = AnimatedImageCanvas()
        canvas.isUserInteractionEnabled = false
        textView.addSubview(canvas)
        canvases[location] = canvas
        return canvas
    }

    private func load(_ token: String, in textView: NSTextView) {
        guard loading.insert(token).inserted, let url = EmojiReference(rawToken: token).imageURL(size: 64) else { return }
        Task { [weak self, weak textView] in
            let image = try? await SharedAnimatedImageLoader.shared.image(for: url, maximumPixelDimension: 128)
            guard let self else { return }
            loading.remove(token)
            guard let image, let textView else { return }
            decoded[token] = image
            textView.setNeedsLayout()
        }
    }
}
