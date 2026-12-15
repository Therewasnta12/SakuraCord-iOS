import Observation

/// Whether the channel topic popover is open. Toolbar items are rebuilt whenever their content changes
/// (typing, presence, the subtitle), which reset a `@State` flag and closed the popover as it opened.
@MainActor @Observable
final class PadTopicPresentation {
    static let shared = PadTopicPresentation()
    var isPresented = false
}
