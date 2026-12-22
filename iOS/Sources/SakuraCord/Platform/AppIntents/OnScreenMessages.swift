import AppIntents
import SakuraCordModels
import UIKit

extension NativeTimelineCanvasView {
    /// Tells Siri which messages are on screen, so "unsend that" or "what does this say" has something to point at.
    /// The canvas draws its rows itself, so there are no per-message views to annotate.
    func attachMessageEntities() {
        appEntityUIElementProvider = { [weak self] _, context in
            guard let self, AppIntentsCapability.readMessages.isAllowed else { return [] }
            return context.requests.flatMap { request -> [AppEntityUIElement] in
                guard case let .visible(rect) = request else { return [] }
                return self.messageElements(in: rect)
            }
        }
    }

    private func messageElements(in rect: CGRect) -> [AppEntityUIElement] {
        var elements: [AppEntityUIElement] = []
        forEachDisplayedRow(in: rect) { index in
            guard let message = items[index].messageRow?.message, message.outboxState == .confirmed else { return }
            let id = MessageEntity.id(channelID: message.channelID, messageID: message.id)
            elements.append(AppEntityUIElement(identifier: EntityIdentifier(for: MessageEntity.self, identifier: id), bounds: rowFrame(at: index)))
        }
        return elements
    }
}
