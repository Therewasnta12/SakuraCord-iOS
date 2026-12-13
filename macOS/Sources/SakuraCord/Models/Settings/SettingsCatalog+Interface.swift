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
            .adaptiveReplyColors, page: .interface, section: .interfaceMessages,
            label: "Adaptive reply colors",
            help: "Switch the replied-to message between light and dark text to match a chat wallpaper's brightness.",
            keywords: ["reply", "contrast", "readable", "wallpaper", "bright", "color"], scope: .appWideLocal
        ),
        control(
            .glassReplyBubble, page: .interface, section: .interfaceMessages,
            label: "Glass reply bubble",
            help: "Wrap the replied-to message in a translucent glass bubble.",
            keywords: ["reply", "liquid glass", "bubble", "contrast", "readable"], scope: .appWideLocal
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
            .chatWallpaperOverrides, page: .interface, section: .interfaceChatWallpaper,
            label: "Chat-specific wallpapers", help: "Return every chat to the default wallpaper.",
            keywords: ["wallpaper", "per chat", "per channel", "reset"], scope: .appWideLocal
        ),
        control(
            .chatWallpaperTint, page: .interface, section: .interfaceChatWallpaper,
            label: "Wallpaper tint", help: "Choose how much the background softens the wallpaper.",
            keywords: ["wallpaper", "tint", "dim", "fade", "white", "opacity"], scope: .appWideLocal
        ),
    ]
}
