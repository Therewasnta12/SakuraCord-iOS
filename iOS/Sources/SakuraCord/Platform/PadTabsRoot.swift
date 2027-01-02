@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI
import UIKit

/// The Tabs navigation style: three pages over one bottom bar, standing where the sidebar does in Classic.
struct PadTabsRoot<Servers: View>: View {
    let model: AppModel
    @Binding var compactColumn: NavigationSplitViewColumn
    @ViewBuilder let servers: Servers
    /// Its own state, so the page never passes through another while the model catches up with a choice.
    @State private var page = Destination.servers
    @State private var lastGuildID: GuildID?
    /// Once visited, the inbox stays mounted so it doesn't build mid-transition or vanish on leaving.
    @State private var hasShownNotifications = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Destination: Int { case servers, messages, notifications }

    /// The Servers tab has these under its channel list; a call stays controllable from the other pages.
    @ViewBuilder private var callControls: some View {
        if let channel = model.activeVoiceChannel {
            VoiceSidebarControlPanel(model: model) {
                model.navigate(to: channel.id)
                openDetail(channel.id)
            }
            .padding(.horizontal, 10)
        }
    }

    var body: some View {
        // Every page stays alive, so each keeps its scroll position while another is up.
        ZStack {
            screen(.servers) {
                // Stacked, as the sidebar's list takes no inset from outside its own column.
                VStack(spacing: 0) {
                    PadTabsServerHeader(model: model, isCurrent: page == .servers).zIndex(1)
                    // The sidebar's clip is open above, so rows would otherwise show behind the header's buttons.
                    servers
                        .mask {
                            VStack(spacing: 0) {
                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                                Color.black
                            }
                            .ignoresSafeArea(.container, edges: .bottom)
                        }
                        // Starts under the header, so the blur's full-strength edge is never seen.
                        .overlay(alignment: .top) { PadEdgeBlur(edge: .top).frame(height: 32).padding(.top, -8) }
                }
            }
            screen(.messages) {
                PadTabsMessages(model: model, isCurrent: page == .messages, openDetail: openDetail)
            }
            screen(.notifications) {
                if page == .notifications || hasShownNotifications {
                    VStack(spacing: 8) {
                        Text("Notifications").font(.title3.bold()).frame(height: 44)
                        InboxPopoverView(model: model, padFillsSpace: true).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        // Outside the inset, so the call controls and bar blur change with the page instead of popping.
        .animation(.snappy(duration: 0.4), value: page)
        .background { SakuraCordThemeBackground().ignoresSafeArea() }
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onChange(of: model.selectedGuildID, initial: true) { _, guildID in
            if let guildID {
                lastGuildID = guildID
                page = .servers
            } else if page == .servers {
                page = .messages
            }
        }
        .onChange(of: page) { old, new in
            if new == .notifications { hasShownNotifications = true }
            if new == .notifications { model.presentInbox() } else if old == .notifications { model.dismissInbox() }
        }
        // Under the drawer the page never disappears, so picking a notification and coming back are followed here.
        .onChange(of: model.inbox.isPresented) { _, isPresented in
            guard !isPresented, page == .notifications, PadLayout.forModel(model).drawerIsOpen else { return }
            // The pick's channel isn't selected yet; if it is a new one, the drawer host takes over and waits for it.
            let layout = PadLayout.forModel(model)
            layout.pendingOpen?.cancel()
            layout.pendingOpen = Task {
                guard (try? await Task.sleep(for: .milliseconds(150))) != nil,
                      !model.inbox.isPresented, page == .notifications, layout.drawerIsOpen else { return }
                closeDrawer()
            }
        }
        .onChange(of: PadLayout.forModel(model).drawerIsOpen) { _, isOpen in
            guard page == .notifications else { return }
            // Closing the drawer with the inbox still open would float it over the chat.
            if isOpen { model.presentInbox() } else { model.dismissInbox() }
        }
    }

    private func screen(_ destination: Destination, @ViewBuilder content: () -> some View) -> some View {
        let isCurrent = page == destination
        return content()
            // The old page is gone before the new one shows, so two lists don't ghost over each other.
            .modifier(PadRampFade(value: isCurrent ? 1 : 0, clear: 0.5, opaque: 1))
            .offset(x: isCurrent || reduceMotion ? 0 : destination.rawValue < page.rawValue ? -28 : 28)
            .allowsHitTesting(isCurrent)
            .accessibilityHidden(!isCurrent)
    }

    @ViewBuilder private var bottom: some View {
        let search = PadDirectMessageSearchState.shared
        if !search.isActive, !(page == .servers && search.isSearchingServers) {
            VStack(spacing: 8) {
                if page != .servers { callControls.transition(.opacity) }
                HStack(spacing: 0) {
                    // The system's own tab bar, standing alone: it brings the glass selector that follows a finger,
                    // and leaves room for Settings and the avatar beside it.
                    PadSystemTabBar(selection: page.rawValue) { select(Destination(rawValue: $0) ?? .servers) }
                        .frame(height: 62)
                        .padding(.horizontal, -10)
                        // The bar draws its glass above its frame's middle; this lines it up with the capsule beside it.
                        .offset(y: 9)
                    PadTabsAccount(model: model).padding(.trailing, 10)
                }
            }
            .animation(.snappy(duration: 0.4), value: model.activeVoiceChannel?.id)
            // Sits down beside the home indicator, as the system's tab bar does.
            .padding(.bottom, -14)
            .background {
                // The server strip blurs what runs under it itself.
                if page != .servers {
                    PadEdgeBlur(edge: .bottom, hold: 0.5).padding(.top, -8).ignoresSafeArea()
                }
            }
            // Drops out of the keyboard's way as a search opens, and rises back after it.
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func openDetail(_ channelID: ChannelID? = nil) {
        PadNavigationStyle.open(model, showing: channelID) {
            compactColumn = .detail
            closeDrawer()
        }
    }

    private func closeDrawer() {
        withAnimation(PadNavigationStyle.drawerAnimation) { PadLayout.forModel(model).drawerIsOpen = false }
    }

    private func select(_ destination: Destination) {
        switch destination {
        case .servers:
            let first = model.serverRailPresentation.items.lazy.compactMap(\.firstGuildID).first
            if model.selectedGuildID == nil, let guildID = lastGuildID ?? first { model.selectGuild(guildID) }
            if model.selectedGuildID != nil { page = .servers }
        case .messages:
            // The server stays selected: leaving it would reload the chat on the way out and back.
            page = .messages
        case .notifications:
            page = .notifications
        }
    }
}

/// Fades by where an animated value is rather than by time, so a fade reverses with a spring or follows a finger.
struct PadRampFade: ViewModifier, Animatable {
    var value: CGFloat
    /// The values the content is fully clear and fully opaque at, in either order.
    let clear: CGFloat
    let opaque: CGFloat

    var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(min(1, max(0, (value - clear) / (opaque - clear))))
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

private struct PadSystemTabBar: UIViewRepresentable {
    let selection: Int
    let select: (Int) -> Void

    final class Coordinator: NSObject, UITabBarDelegate {
        var select: (Int) -> Void = { _ in }
        func tabBar(_: UITabBar, didSelect item: UITabBarItem) { select(item.tag) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITabBar {
        let bar = UITabBar()
        bar.items = [
            (String(localized: "Servers"), "square.stack.3d.up.fill"),
            (String(localized: "Messages"), "message.fill"),
            (String(localized: "Notifications"), "bell.fill"),
        ].enumerated().map { UITabBarItem(title: $0.element.0, image: UIImage(systemName: $0.element.1), tag: $0.offset) }
        bar.delegate = context.coordinator
        return bar
    }

    func updateUIView(_ bar: UITabBar, context: Context) {
        context.coordinator.select = select
        bar.tintColor = UIColor(PadAccent.vivid)
        let item = bar.items?[selection]
        if bar.selectedItem !== item { bar.selectedItem = item }
    }
}

/// Settings and your profile, in a capsule beside the tab bar.
private struct PadTabsAccount: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Button {
                // NSOpenSettingsAction's notification.
                NotificationCenter.default.post(name: Notification.Name("SakuraCordOpenSettings"), object: nil)
            } label: {
                Image(systemName: "gearshape.fill").font(.title3).frame(width: 40, height: 52).contentShape(.rect)
            }
            .accessibilityLabel("Settings")
            Button {
                if let user = model.currentUser { model.padShowProfile(user) }
            } label: {
                AvatarView(name: model.currentUser?.displayName ?? "", url: model.currentUser?.avatarURL, size: 36, animates: false)
                    .frame(width: 44, height: 52)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Your Profile")
        }
        .buttonStyle(.plain)
        .padding(4)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}
