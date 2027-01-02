import SwiftUI

nonisolated extension SettingsControlID {
    static let padNavigationLayout = Self(rawValue: "pad.navigation-layout")
    static let padChannelList = Self(rawValue: "pad.channel-list")
    static let padAccentColor = Self(rawValue: "pad.accent-color")
    static let padTypingStyle = Self(rawValue: "pad.typing-style")
    static let padAppIcon = Self(rawValue: "pad.app-icon")
    static let padBubbleStyle = Self(rawValue: "pad.bubble-style")
    static let padSpatialAudio = Self(rawValue: "pad.spatial-audio")
    static let padListeningStatus = Self(rawValue: "pad.listening-status")
    static let padLiveActivities = Self(rawValue: "pad.live-activities")
    static let padOngoingCall = Self(rawValue: "pad.ongoing-call")
    static let padIncomingCall = Self(rawValue: "pad.incoming-call")
    static let padServerEvents = Self(rawValue: "pad.server-events")
    static let padRustNetworking = Self(rawValue: "pad.rust-networking")
    static let padFocusSync = Self(rawValue: "pad.focus-sync")
    static let padStackedTyping = Self(rawValue: "pad.stacked-typing")
}

/// Search entries for the settings only the phone has. Their own views store them.
nonisolated extension SettingsCatalog {
    static let padControls: [SettingsControlMetadata] = [
        pad(.padNavigationLayout, .appearance, "Navigation style", "Classic sidebar or Tabs V2 bottom bar.", ["interface style", "tabs", "tab bar", "classic", "default"]),
        pad(.padChannelList, .appearance, "Channel list", "Slide-out drawer or back button.", ["drawer", "sidebar", "back button"]),
        pad(.padAccentColor, .appearance, "Accent Colour", "The colour of buttons, toggles and highlights.", ["accent color", "tint"]),
        pad(.padTypingStyle, .appearance, "Typing indicator", "Bubble or classic line.", ["typing", "dots"]),
        pad(.padAppIcon, .appearance, "App Icon", "Choose or import the Home Screen icon.", ["icon", "home screen"]),
        pad(.padBubbleStyle, .interface, "Bubble style", "The shape of message bubbles.", ["tail", "iMessage"]),
        pad(.padSpatialAudio, .voiceVideo, "Spatial Audio on AirPods", "Spatializes voice messages and app sounds.", ["airpods", "headphones"]),
        pad(.padListeningStatus, .contentSocial, "Share Apple Music", "Show the song playing as your Discord status.", ["listening", "music", "status"]),
        pad(.padLiveActivities, .liveActivities, "Live Activities", "Calls and events on the Lock Screen and Dynamic Island.", ["enable", "disable"]),
        pad(.padOngoingCall, .liveActivities, "Ongoing call", "Live Activity for the call you are in.", ["mute", "hang up"]),
        pad(.padIncomingCall, .liveActivities, "Incoming call", "Live Activity with Accept and Decline.", ["ringing"]),
        pad(.padServerEvents, .liveActivities, "Scheduled server events", "Which servers' events show, and in what order.", ["events", "priority"]),
        pad(.padRustNetworking, .experimental, "Rust Networking (Beta)", "Connect through the Rust network stack.", ["network", "performance"]),
        pad(.padFocusSync, .experimental, "Sync status with Focus", "Change your status while a Focus is on.", ["Do Not Disturb", "mute"]),
        pad(.padStackedTyping, .experimental, "Stacked Typing Avatars", "Show everyone who is typing.", ["typing", "avatars"]),
    ]

    private static func pad(
        _ id: SettingsControlID, _ page: SettingsPageID,
        _ label: String.LocalizationValue, _ help: String.LocalizationValue, _ keywords: [String.LocalizationValue]
    ) -> SettingsControlMetadata {
        control(
            id, page: page, section: SettingsSectionID(rawValue: id.rawValue),
            label: label, help: help, keywords: keywords,
            scope: .appWideLocal, reset: .notApplicable
        )
    }
}

private struct PadSettingsAnchor: ViewModifier {
    let id: SettingsControlID
    @Environment(\.settingsNavigationState) private var state

    func body(content: Content) -> some View {
        if let state { content.settingsControlAnchor(id, state: state) } else { content }
    }
}

extension View {
    /// Lets a search result scroll to this row, from a view that isn't handed the Settings state.
    func padSettingsAnchor(_ id: SettingsControlID) -> some View { modifier(PadSettingsAnchor(id: id)) }
}
