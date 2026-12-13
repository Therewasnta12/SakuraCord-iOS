import Foundation

nonisolated extension SettingsCatalog {
    static let interfacePage = page(
        .interface, group: .preferences, title: "Appearance", image: "circle.lefthalf.filled",
        help: "Choose interface size, message appearance, input bar icons, timestamps, and chat wallpapers.",
        keywords: ["messages", "bubbles", "density", "composer", "input bar", "clock", "timestamp", "zoom", "size"]
    )

    static let interfaceControls: [SettingsControlMetadata] = [
        control(
            .interfaceSize,
            page: .interface,
            section: .interfaceSize,
            label: "Interface size",
            help: "Make text, icons, and controls throughout SakuraCord smaller or larger.",
            keywords: ["zoom", "scale", "text size", "font size", "larger", "smaller", "readability"],
            scope: .appWideLocal
        ),
        control(
            .messageAppearance,
            page: .interface,
            section: .interfaceMessages,
            label: "Server channels",
            help: "Choose the message layout for server channels and threads.",
            keywords: ["messages", "bubbles", "iMessage", "chat", "layout", "default"],
            scope: .appWideLocal
        ),
        control(
            .directMessageAppearance, page: .interface, section: .interfaceMessages,
            label: "Direct messages", help: "Choose the message layout for one-to-one conversations.",
            keywords: ["DM", "private", "bubbles", "default", "layout"], scope: .appWideLocal
        ),
        control(
            .groupMessageAppearance, page: .interface, section: .interfaceMessages,
            label: "Group chats", help: "Choose the message layout for group direct messages.",
            keywords: ["group DM", "bubbles", "default", "layout"], scope: .appWideLocal
        ),
        control(
            .outgoingBubbleColor, page: .interface, section: .interfaceMessages,
            label: "Your bubble color", help: "Choose the color of your own messages in bubble layouts.",
            keywords: ["bubbles", "color", "blurple", "iMessage", "SMS", "green", "blue", "own messages"],
            scope: .appWideLocal
        ),
        control(
            .messageDensity,
            page: .interface,
            section: .interfaceMessages,
            label: "Density",
            help: "Adjust the vertical spacing between messages.",
            keywords: ["messages", "density", "spacing", "compact", "comfortable"],
            scope: .appWideLocal
        ),
        control(
            .composerBarAppearance,
            page: .interface,
            section: .interfaceInputBar,
            label: "Input bar",
            help: "Choose the current split input bar or SakuraCord's legacy unified input bar.",
            keywords: ["composer", "message input", "default", "legacy", "pill"],
            scope: .appWideLocal
        ),
        control(
            .resetMessageAppearance,
            page: .interface,
            section: .interfaceMessages,
            label: "Reset to Defaults",
            help: "Restore the default message layout and density without changing other Appearance settings.",
            keywords: ["messages", "defaults", "restore", "reset", "density"],
            scope: .appWideLocal,
            reset: .categoryAction
        ),
        control(
            .replyStyle, page: .interface, section: .interfaceMessages,
            label: "Reply style",
            help: "Wrap the replied-to message in a glass bubble, give it a shadow, or match its text color to the chat wallpaper's brightness.",
            keywords: ["reply", "liquid glass", "bubble", "adaptive", "contrast", "readable", "wallpaper", "color"],
            scope: .appWideLocal
        ),
        control(
            .replyShadow, page: .interface, section: .interfaceMessages,
            label: "Reply shadow",
            help: "Adds a soft drop shadow under the reply bubble so it stands out from the wallpaper.",
            keywords: ["reply", "shadow", "bubble", "depth", "wallpaper", "blend"],
            scope: .appWideLocal
        ),
        control(
            .timestampFormat,
            page: .interface,
            section: .interfaceTime,
            label: "Timestamp format",
            help: "Use the locale-aware system clock or an explicit 12- or 24-hour clock.",
            keywords: ["clock", "time", "12 hour", "24 hour", "timestamp"],
            scope: .appWideLocal
        ),
        control(
            .timestampSeconds,
            page: .interface,
            section: .interfaceTime,
            label: "Show seconds",
            help: "Include seconds in message timestamps, including grouped messages.",
            keywords: ["clock seconds", "precise time", "grouped timestamp"],
            scope: .appWideLocal
        ),
        control(
            .alwaysShowTimestamps, page: .interface, section: .interfaceTime,
            label: "Always show timestamps", help: "Keep grouped message timestamps visible without hovering.",
            keywords: ["time", "hover", "grouped"], scope: .appWideLocal
        ),
        control(
            .composerIcons, page: .interface, section: .interfaceInputBar,
            label: "Input bar icons", help: "Drag icons to reorder them.",
            keywords: ["composer", "GIF", "sticker", "emoji", "reorder"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperEnabled, page: .interface, section: .interfaceChatWallpaper,
            label: "Chat wallpapers", help: "Show a wallpaper behind conversations.",
            keywords: ["wallpaper", "background", "chat background", "photo"], scope: .appWideLocal
        ),
        control(
            .chatWallpaper, page: .interface, section: .interfaceChatWallpaper,
            label: "Default wallpaper", help: "Choose the wallpaper chats use unless they have their own.",
            keywords: ["wallpaper", "background", "gradient", "photo", "image"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperSync, page: .interface, section: .interfaceChatWallpaper,
            label: "Same wallpaper for all chats",
            help: "Show the default wallpaper in every chat, ignoring chat-specific ones.",
            keywords: ["wallpaper", "sync", "everywhere", "all chats", "per chat"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperOverrides, page: .interface, section: .interfaceChatWallpaper,
            label: "Chat-specific wallpapers", help: "Return every chat to the default wallpaper.",
            keywords: ["wallpaper", "per chat", "per channel", "reset"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperTint, page: .interface, section: .interfaceChatWallpaper,
            label: "Wallpaper tint", help: "Choose how much the background softens the wallpaper.",
            keywords: ["wallpaper", "tint", "dim", "fade", "white", "opacity"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperBlur, page: .interface, section: .interfaceChatWallpaper,
            label: "Wallpaper blur", help: "Soften the wallpaper behind messages.",
            keywords: ["wallpaper", "blur", "soften", "focus"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperSyncAppearance, page: .interface, section: .interfaceChatWallpaper,
            label: "Same tint and blur for all chats",
            help: "Turn off to let each chat set its own wallpaper tint and blur.",
            keywords: ["wallpaper", "tint", "blur", "sync", "per chat"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperAppearanceOverrides, page: .interface, section: .interfaceChatWallpaper,
            label: "Chat-specific tint and blur", help: "Per-chat tint and blur used when sync is off.",
            keywords: ["wallpaper", "tint", "blur", "per chat", "reset"], scope: .appWideLocal
        ),
    ]
}
