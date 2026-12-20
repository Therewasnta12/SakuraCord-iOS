import Foundation

nonisolated extension SettingsCatalog {
    static let experimentsPage = page(
        .experiments, group: .sakuraCord, title: "Experiments", image: "flask.fill",
        help: "Try unfinished performance features. They may change or disappear between builds.",
        keywords: ["experimental", "beta", "performance", "metal", "gpu", "acceleration"]
    )

    static let experimentsControls: [SettingsControlMetadata] = [
        control(
            .timelineGPUDrawing, page: .experiments, section: .experimentsRendering,
            label: "Metal-accelerated timeline drawing",
            help: "Hand message timeline drawing to the GPU instead of the main thread. Reopen a chat to apply.",
            keywords: ["metal", "gpu", "hardware", "acceleration", "performance", "lag", "scroll", "timeline"],
            scope: .appWideLocal
        ),
        control(
            .attachmentStack, page: .experiments, section: .experimentsRendering,
            label: "Stack attachments",
            help: "Show a message's photos and videos as a swipeable stack with a button to expand them all. Reopen a chat to apply.",
            keywords: ["attachment", "stack", "gallery", "images", "swipe", "imessage"], scope: .appWideLocal
        ),
    ]
}
