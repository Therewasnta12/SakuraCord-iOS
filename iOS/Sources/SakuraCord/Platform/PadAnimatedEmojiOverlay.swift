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
    private static let clear = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }

    func sync(in textView: NSTextView) {
        let storage = textView.textStorage
        let layoutManager = textView.layoutManager
        var live: Set<Int> = []
        storage.enumerateAttribute(.discordEmojiToken, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let token = value as? String, token.hasPrefix("<a:"),
                  let attachment = storage.attribute(.attachment, at: range.location, effectiveRange: nil) as? NSTextAttachment
            else { return }
            guard let image = decoded[token] else { load(token, in: textView); return }
            let glyph = layoutManager.glyphIndexForCharacter(at: range.location)
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let baseline = layoutManager.location(forGlyphAt: glyph)
            let size = attachment.bounds.size
            let canvas = canvases[range.location] ?? makeCanvas(at: range.location, in: textView)
            canvas.frame = CGRect(
                x: line.minX + baseline.x + textView.textContainerInset.left,
                y: line.minY + baseline.y - attachment.bounds.origin.y - size.height + textView.textContainerInset.top,
                width: size.width,
                height: size.height
            )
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
