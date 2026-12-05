import UIKit

extension MentionPresentation {
    /// A mention is one unbreakable run, so on a phone a long name would spill out of its bubble.
    /// shortcut: counts characters rather than measuring width, until a mention still overflows.
    nonisolated var displayLabel: String {
        guard UITraitCollection.current.userInterfaceIdiom == .phone, label.count > 22 else { return label }
        return label.prefix(21) + "…"
    }
}
