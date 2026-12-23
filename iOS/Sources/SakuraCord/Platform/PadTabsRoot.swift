@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// The Tabs navigation style: the bottom bar that stands where the sidebar does in Classic.
struct PadTabsRoot<Servers: View>: View {
    let model: AppModel
    @Binding var compactColumn: NavigationSplitViewColumn
    @ViewBuilder let servers: Servers
    @State private var showsNotifications = false
    @State private var lastGuildID: GuildID?

    enum Destination { case servers, messages, notifications }

    /// The Servers tab has these under its channel list; a call stays controllable from the other pages.
    @ViewBuilder private var callControls: some View {
        if let channel = model.activeVoiceChannel {
            VoiceSidebarControlPanel(model: model) {
                model.navigate(to: channel.id)
                openDetail()
            }
            .padding(.horizontal, 10)
        }
    }

    var body: some View {
        TabView(selection: selection) {
            Tab(value: Destination.servers) {
                page {
                    VStack(spacing: 0) {
                        PadTabsServerHeader(model: model).zIndex(1)
                        servers
                    }
                }
            }
            Tab(value: Destination.messages) {
                page(showsCall: true, blurs: true) { PadTabsMessages(model: model, openDetail: openDetail) }
            }
            Tab(value: Destination.notifications) {
                page(showsCall: true, blurs: true) {
                    VStack(spacing: 8) {
                        Text("Notifications").font(.title3.bold()).frame(height: 44)
                        InboxPopoverView(model: model, padFillsSpace: true).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background { SakuraCordThemeBackground() }
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    .onAppear { model.presentInbox() }
                }
            }
        }
        .onChange(of: model.selectedGuildID, initial: true) { _, guildID in
            guard let guildID else { return }
            lastGuildID = guildID
            showsNotifications = false
        }
        // Under the drawer the page never disappears, so picking a notification and coming back are followed here.
        .onChange(of: model.inbox.isPresented) { _, isPresented in
            if !isPresented, showsNotifications, PadLayout.forModel(model).drawerIsOpen { closeDrawer() }
        }
        .onChange(of: PadLayout.forModel(model).drawerIsOpen) { _, isOpen in
            guard showsNotifications else { return }
            // Closing the drawer with the inbox still open would float it over the chat.
            if isOpen { model.presentInbox() } else { model.dismissInbox() }
        }
    }

    /// A page with the bar under it, in place of the system's, which has no room for Settings beside the avatar.
    private func page(showsCall: Bool = false, blurs: Bool = false, @ViewBuilder content: () -> some View) -> some View {
        content()
            .toolbarVisibility(.hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !PadDirectMessageSearchState.shared.isActive {
                    VStack(spacing: 8) {
                        if showsCall { callControls }
                        PadTabsBar(model: model, selection: selection)
                    }
                    .background {
                        if blurs { PadEdgeBlur(edge: .bottom, hold: 0.6).padding(.top, -28).ignoresSafeArea() }
                    }
                }
            }
    }

    private func openDetail() {
        compactColumn = .detail
        closeDrawer()
    }

    private func closeDrawer() {
        withAnimation(PadNavigationStyle.drawerAnimation) { PadLayout.forModel(model).drawerIsOpen = false }
    }

    /// Follows the model, so a notification tap or a link lands on the matching tab.
    private var selection: Binding<Destination> {
        Binding {
            if showsNotifications { return .notifications }
            return model.selectedGuildID == nil && !model.showsFavorites ? .messages : .servers
        } set: { destination in
            switch destination {
            case .servers:
                let first = model.serverRailPresentation.items.lazy.compactMap(\.firstGuildID).first
                if model.selectedGuildID == nil, !model.showsFavorites, let guildID = lastGuildID ?? first {
                    model.selectGuild(guildID)
                }
            case .messages:
                if model.selectedGuildID != nil || model.showsFavorites { model.selectGuild(nil) }
            case .notifications:
                break
            }
            showsNotifications = destination == .notifications
        }
    }
}

private extension ServerRailPresentationItem {
    var firstGuildID: GuildID? {
        switch self {
        case .guild(let entry): entry.id
        case .folder(let folder): folder.guildEntries.first?.id
        }
    }
}

/// The floating bar: the three pages in one capsule, Settings and your profile in the other.
private struct PadTabsBar<Root: View>: View {
    let model: AppModel
    @Binding var selection: PadTabsRoot<Root>.Destination
    /// Where the finger is along the three pages while it slides the selector.
    @GestureState private var dragX: CGFloat?
    @State private var pagesWidth: CGFloat = 0

    private var destinations: [PadTabsRoot<Root>.Destination] { [.servers, .messages, .notifications] }
    private var itemWidth: CGFloat { pagesWidth / 3 }

    private func destination(at x: CGFloat) -> PadTabsRoot<Root>.Destination {
        destinations[min(max(Int(x / max(itemWidth, 1)), 0), 2)]
    }

    private var highlighted: PadTabsRoot<Root>.Destination { dragX.map(destination(at:)) ?? selection }

    private var selector: some View {
        let isDragging = dragX != nil
        let rest = CGFloat(destinations.firstIndex(of: selection) ?? 0) * itemWidth
        let x = dragX.map { min(max($0 - itemWidth / 2, 0), itemWidth * 2) } ?? rest
        // Under the labels at rest; lifted over them while held, so the glass bends them like a lens.
        return Color.clear
            .glassEffect(isDragging ? .clear.interactive() : .regular.tint(.primary.opacity(0.08)), in: Capsule())
            .frame(width: itemWidth, height: 52)
            .scaleEffect(isDragging ? 1.18 : 1)
            .offset(x: x)
            .allowsHitTesting(false)
            .zIndex(isDragging ? 1 : -1)
    }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ZStack(alignment: .leading) {
                    selector
                    HStack(spacing: 0) {
                        item("Servers", "square.stack.3d.up.fill", .servers)
                        item("Messages", "message.fill", .messages)
                        item("Notifications", "bell.fill", .notifications)
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { pagesWidth = $0 }
                .highPriorityGesture(
                    DragGesture(minimumDistance: 8)
                        .updating($dragX) { value, x, _ in x = value.location.x }
                        .onEnded { value in
                            withAnimation(.bouncy) { selection = destination(at: value.location.x) }
                        }
                )
                .animation(.bouncy(duration: 0.3), value: dragX == nil)
                .sensoryFeedback(.selection, trigger: highlighted)
                .padding(4)
                .glassEffect(.regular.interactive(), in: Capsule())
                account
            }
        }
        .padding(.horizontal, 12)
        // Sits down beside the home indicator, as the system's tab bar does.
        .padding(.bottom, -14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func item(_ title: LocalizedStringKey, _ symbol: String, _ destination: PadTabsRoot<Root>.Destination) -> some View {
        let isSelected = highlighted == destination
        return Button { withAnimation(.bouncy) { selection = destination } } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol).font(.title3).frame(height: 26)
                Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(isSelected ? AnyShapeStyle(PadAccent.vivid) : AnyShapeStyle(.primary))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var account: some View {
        HStack(spacing: 0) {
            Button {
                // NSOpenSettingsAction's notification.
                NotificationCenter.default.post(name: Notification.Name("SakuraCordOpenSettings"), object: nil)
            } label: {
                Image(systemName: "gearshape.fill").font(.title3).frame(width: 44, height: 52).contentShape(.rect)
            }
            .accessibilityLabel("Settings")
            Button {
                if let user = model.currentUser { model.padShowProfile(user) }
            } label: {
                AvatarView(name: model.currentUser?.displayName ?? "", url: model.currentUser?.avatarURL, size: 36, animates: false)
                    .frame(width: 48, height: 52)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Your Profile")
        }
        .buttonStyle(.plain)
        .padding(4)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}
