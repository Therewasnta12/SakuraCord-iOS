import AppKitShim
import SakuraCordModels
import UIKit

extension NativeTimelineCanvasView {
    /// The message's quick reactions as a row of emoji at the top of its long-press menu.
    func quickReactionMenuItem(for message: Message, react: @escaping (String, Message) -> Void) -> NSMenuItem? {
        guard let reactions = model?.quickReactions(for: message), !reactions.isEmpty else { return nil }
        let row = NSMenu()
        row.ak_isEmojiRow = true
        for reaction in reactions {
            let item = actionItem(reaction.name, systemImage: "") { react(reaction.token, message) }
            item.image = ComposerEmojiImageStore.shared.cachedImage(for: reaction.token) ?? Self.emojiImage(reaction.token)
            item.state = reaction.isApplied ? .on : .off
            row.addItem(item)
        }
        let item = NSMenuItem(title: "Quick Reactions", action: nil, keyEquivalent: "")
        item.submenu = row
        return item
    }

    private static func emojiImage(_ emoji: String) -> UIImage {
        let text = emoji as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 26)]
        let size = text.size(withAttributes: attributes)
        return UIGraphicsImageRenderer(size: size).image { _ in text.draw(at: .zero, withAttributes: attributes) }
            .withRenderingMode(.alwaysOriginal)
    }
}
