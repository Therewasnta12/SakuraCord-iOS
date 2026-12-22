import Foundation

nonisolated extension SettingsCatalog {
    static let contentSocialPage = page(
        .contentSocial, group: .dataSecurity, title: "Content and Social", image: "bubble.left.and.bubble.right",
        help: "Filter sensitive media and spam, and choose what activity you share.",
        keywords: ["content", "social", "explicit", "spam", "activity"]
    )

    static let contentSocialControls: [SettingsControlMetadata] = [
        control(
            .sensitiveContentFilters, page: .contentSocial,
            section: .contentSensitiveMedia, label: "Sensitive content filters",
            help: "Blur, hide or show media that Discord flags as sexually explicit or graphic.",
            keywords: ["explicit", "NSFW", "gore", "blur", "hide", "mature", "graphic"],
            scope: .appWideLocal, persistence: .appPreferences, reset: .registeredLocalValue
        ),
        control(
            .directMessageSpamFilter, page: .contentSocial,
            section: .contentDirectMessageSpam, label: "Direct Message spam",
            help: "Choose which direct messages Discord filters into the spam inbox.",
            keywords: ["spam", "DM", "filter", "message requests"],
            owner: .appModel, scope: .discordSynchronized, persistence: .discordManaged, reset: .notApplicable
        ),
        control(
            .shareActivity, page: .contentSocial,
            section: .contentActivitySharing, label: "Share my activity",
            help: "Share activity information from games and connected apps.",
            keywords: ["activity", "games", "presence", "playing"],
            owner: .appModel, scope: .discordSynchronized, persistence: .discordManaged, reset: .notApplicable
        ),
    ]
}
