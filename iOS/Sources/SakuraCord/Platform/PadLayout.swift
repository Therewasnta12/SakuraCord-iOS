import Observation
import SakuraCordModels
import SwiftUI

/// What a window too small for the macOS layout gives up. macOS holds its windows
/// to a minimum size; an iPadOS window can be as narrow as a phone.
@Observable
final class PadLayout {
    private static let layouts = NSMapTable<AppModel, PadLayout>.weakToStrongObjects()

    /// Windows differ in width, and each window has its own model.
    static func forModel(_ model: AppModel) -> PadLayout {
        if let layout = layouts.object(forKey: model) { return layout }
        let layout = PadLayout()
        layouts.setObject(layout, forKey: model)
        return layout
    }

    /// Whether the search field waits as a button until it is used.
    var collapsesSearch = false
    /// The field's width while in use in a collapsing window.
    var expandedSearchWidth = ChatChromeMetrics.toolbarSearchMaximumFieldWidth
    /// Whether the drawer navigation style shows the channel list beside the conversation.
    var drawerIsOpen = false
    /// How far the conversation card has slid right, and the fraction of its full travel.
    var drawerOffset: CGFloat = 0
    var drawerProgress: CGFloat = 0
    var moreMenuIsOpen = false { didSet { Self.moreMenuIsPresented = moreMenuIsOpen } }
    /// Read by the title overlay, which otherwise returns above the window's newest view: the » menu draws over the title pills.
    static var moreMenuIsPresented = false
    /// The channel a server switch restored, which the drawer leaves open over rather than closing as for a pick.
    @ObservationIgnored var restoredChannelID: ChannelID?
    /// The profile the phone's one profile card is showing.
    var profileRequestID: UUID?

    @ObservationIgnored private var wasNarrow: Bool?
    @ObservationIgnored private var closedMemberList = false

    /// A workspace with too little room for the member list beside its conversation.
    static func isNarrow(_ width: CGFloat) -> Bool {
        width < ChatChromeMetrics.memberListWidth + InterfaceScale.metric(360)
    }

    /// Behind a column covering the conversation, in the theme's own surface.
    static func coverColor(isDark: Bool) -> UIColor {
        let base = UIColor.secondarySystemBackground
            .resolvedColor(with: UITraitCollection(userInterfaceStyle: isDark ? .dark : .light))
        return SakuraCordThemeStore.shared.committedTheme.discordTinted(base, isDark: isDark)
    }

    /// A conversation opened in a narrow window starts without a panel covering it.
    func closeMemberListIfNarrow(model: AppModel) {
        guard wasNarrow == true, model.workspacePresentation.supplementaryPane == .memberInspector else { return }
        closedMemberList = true
        model.toggleMemberInspector()
    }

    /// Closes the member list as the window becomes too narrow and brings it back as
    /// the window widens. Opening it while narrow stays the reader's choice.
    func detailWidthChanged(_ width: CGFloat, model: AppModel) {
        guard width > 0 else { return }
        let collapses = width < ChatChromeMetrics.memberListWidth + InterfaceScale.metric(340)
        if collapsesSearch != collapses { collapsesSearch = collapses }
        let expanded = min(ChatChromeMetrics.toolbarSearchMaximumFieldWidth, max(160, width - 140))
        if expandedSearchWidth != expanded { expandedSearchWidth = expanded }

        let narrow = Self.isNarrow(width)
        guard narrow != wasNarrow else { return }
        wasNarrow = narrow
        let pane = model.workspacePresentation.supplementaryPane
        if narrow {
            if pane == .memberInspector {
                closedMemberList = true
                model.toggleMemberInspector()
            }
        } else {
            if closedMemberList, pane == nil { model.toggleMemberInspector() }
            closedMemberList = false
        }
    }
}

/// In a narrow window, opening a conversation closes the sidebar; changing servers
/// leaves it open to choose a channel.
struct PadConversationFollower: ViewModifier {
    let model: AppModel
    let opened: () -> Void
    @State private var guildID: GuildID?

    func body(content: Content) -> some View {
        content
            .onAppear { guildID = model.selectedGuildID }
            .task(id: model.selectedChannelID) {
                try? await Task.sleep(for: .milliseconds(250))
                PadLayout.forModel(model).closeMemberListIfNarrow(model: model)
            }
            .onChange(of: model.selectedChannelID) { _, channelID in
                let sameGuild = guildID == model.selectedGuildID
                guildID = model.selectedGuildID
                if sameGuild, channelID != nil, UIDevice.current.userInterfaceIdiom != .phone { opened() }
            }
    }
}
