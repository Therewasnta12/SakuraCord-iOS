import Foundation
import SakuraCordModels

/// Which attachment leads a message's stack, and whether it is fanned out.
struct AttachmentStackState: Equatable {
    var top = 0
    var isExpanded = false
}

extension AppModel {
    /// Nil while stacking is off, so layout draws the ordinary gallery.
    func attachmentStack(for message: Message) -> AttachmentStackState? {
        UserDefaults.standard.bool(forKey: "settings.experiments.attachmentStack")
            ? attachmentStacks[message.id] ?? .init() : nil
    }

    func updateAttachmentStack(_ id: MessageID, _ change: (inout AttachmentStackState) -> Void) {
        change(&attachmentStacks[id, default: .init()])
        timelinePresentationRevision &+= 1
    }
}
