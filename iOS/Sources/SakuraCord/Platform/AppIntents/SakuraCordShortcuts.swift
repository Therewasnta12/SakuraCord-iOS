@testable import SakuraCordCore
import AppIntents

/// What Siri and Spotlight offer without the user building a shortcut first.
struct SakuraCordShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenConversationIntent(),
            phrases: ["Open \(\.$target) in \(.applicationName)", "Show \(\.$target) on \(.applicationName)"],
            shortTitle: "Open Conversation",
            systemImageName: "bubble.left.and.bubble.right"
        )
        AppShortcut(
            intent: FindLatestMessageIntent(),
            phrases: [
                "What was sent to me in \(\.$conversation) on \(.applicationName)",
                "Show the latest \(.applicationName) message in \(\.$conversation)",
            ],
            shortTitle: "Latest Message",
            systemImageName: "text.bubble"
        )
        AppShortcut(
            intent: JoinCallIntent(),
            phrases: [
                "Join call in \(\.$conversation) on \(.applicationName)",
                "Call \(\.$conversation) on \(.applicationName)",
            ],
            shortTitle: "Join Call",
            systemImageName: "phone"
        )
        AppShortcut(
            intent: SendMessageIntent(),
            phrases: ["Send a \(.applicationName) message to \(\.$conversation)"],
            shortTitle: "Send Message",
            systemImageName: "paperplane"
        )
        AppShortcut(
            intent: UnreadConversationsIntent(),
            phrases: [
                "What’s unread on \(.applicationName)",
                "Do I have unread messages on \(.applicationName)",
            ],
            shortTitle: "Unread",
            systemImageName: "envelope.badge"
        )
        AppShortcut(
            intent: SetStatusIntent(),
            phrases: [
                "Set my \(.applicationName) status to \(\.$status)",
                "Change my \(.applicationName) status to \(\.$status)",
                "Set my status to \(\.$status) on \(.applicationName)",
                "Go \(\.$status) on \(.applicationName)",
                "Change my \(.applicationName) status",
            ],
            shortTitle: "Set Status",
            systemImageName: "circle.lefthalf.filled"
        )
        AppShortcut(
            intent: MuteInCallIntent(),
            phrases: ["Mute me in my \(.applicationName) call"],
            shortTitle: "Mute in Call",
            systemImageName: "mic.slash"
        )
        AppShortcut(
            intent: AddMessageEventIntent(),
            phrases: [
                "Add the event from \(\.$conversation) with \(.applicationName)",
                "Add the \(.applicationName) event from \(\.$conversation) to my calendar",
                "Add an event from \(.applicationName)",
            ],
            shortTitle: "Add Event",
            systemImageName: "calendar.badge.plus"
        )
        AppShortcut(
            intent: SendFriendRequestIntent(),
            phrases: ["Add a friend on \(.applicationName)", "Send a friend request on \(.applicationName)", "Send a \(.applicationName) friend request"],
            shortTitle: "Add Friend",
            systemImageName: "person.badge.plus"
        )
        AppShortcut(
            intent: JoinServerIntent(),
            phrases: ["Join a server on \(.applicationName)", "Join a \(.applicationName) server", "Accept a \(.applicationName) invite"],
            shortTitle: "Join Server",
            systemImageName: "server.rack"
        )
    }
}
