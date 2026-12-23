@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// Hosts the Messages list's Invite button over the whole sidebar, server rail and title included,
/// so nothing beneath the open menu can be tapped by accident.
struct PadInviteMenuHost: ViewModifier {
    let model: AppModel
    var isMessagesPage = false
    @State private var page: PadInviteMenu.Page?
    @State private var target: PadInviteTarget?
    /// Set when the friend sheet is left for the server's invite links, which open once it is gone.
    @State private var linksGuild: Guild?

    private var isAvailable: Bool {
        // Tabs shows it on its Messages page, which stands before the model has left the server.
        (PadNavigationLayout.isTabs ? isMessagesPage : model.selectedGuildID == nil && !model.showsFavorites)
            && !model.isSwitchingAccounts
            && !PadDirectMessageSearchState.shared.isActive
    }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(page != nil)
            .overlay {
                if page != nil {
                    Color.black.opacity(0.25)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { show(nil) }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                if isAvailable {
                    PadInviteMenu(model: model, page: page, show: show, invite: { target = $0 })
                        .padding(.leading, PadNavigationLayout.isTabs ? 0 : ChatChromeMetrics.serverRailWidth)
                        .padding(.horizontal, InterfaceScale.metric(8))
                        .padding(.bottom, PadNavigationLayout.isTabs ? PadInviteMenu.spacing : PadLayout.forModel(model).accountControlHeight + PadInviteMenu.spacing)
                        .transition(.opacity)
                }
            }
            .sheet(item: $target, onDismiss: {
                if let guild = linksGuild { model.presentServerInviteCreation(for: guild) }
                linksGuild = nil
            }, content: { target in
                PadInviteFriendsSheet(model: model, target: target) { linksGuild = $0 }
            })
            .onChange(of: isAvailable) { _, isAvailable in if !isAvailable { page = nil } }
            // The conversation's visible edge stays tappable beside the menu and slides the drawer shut.
            .onChange(of: PadLayout.forModel(model).drawerIsOpen) { _, isOpen in if !isOpen { page = nil } }
    }

    private func show(_ page: PadInviteMenu.Page?) {
        withAnimation(model.animates(.sidebar) ? .spring(duration: 0.38, bounce: 0.16) : nil) { self.page = page }
    }
}

/// A Liquid Glass capsule the invite choices flow up out of; the chosen one stretches into its list of servers or groups.
struct PadInviteMenu: View {
    enum Page: Equatable {
        case choices, servers, groups
    }

    static var spacing: CGFloat { InterfaceScale.metric(6) }
    /// What the Messages list keeps clear beneath its last row.
    static var reservedHeight: CGFloat { height + spacing }
    private static var height: CGFloat { InterfaceScale.metric(44) }

    let model: AppModel
    let page: Page?
    let show: (Page?) -> Void
    let invite: (PadInviteTarget) -> Void
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: Self.spacing) {
            VStack(spacing: Self.spacing) {
                if let page { content(page) }
                Button { show(page == nil ? .choices : nil) } label: {
                    Label(page == nil ? "Invite" : "Close", systemImage: page == nil ? "person.badge.plus" : "xmark")
                        .font(.interface(.body).weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(maxWidth: .infinity)
                        .frame(height: Self.height)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .glassEffectID("invite", in: glass)
                .accessibilityLabel(page == nil ? "Invite" : "Close Invite Menu")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { show(nil) }
    }

    @ViewBuilder
    private func content(_ page: Page) -> some View {
        switch page {
        case .choices:
            choice("Invite to Server", symbol: "server.rack", page: .servers, glassID: "servers")
            choice("Invite to Group Chat", symbol: "person.2.fill", page: .groups, glassID: "groups")
        case .servers:
            let guildIDs = model.serverRailPresentation.orderedNavigationGuildIDs
            destinations(
                "Invite to Server", glassID: "servers", isEmpty: guildIDs.isEmpty,
                emptyTitle: "No Servers", emptyMessage: "Servers you join appear here."
            ) {
                ForEach(guildIDs, id: \.self) { id in
                    if let guild = model.serverRailGuildsByID[id] { serverRow(guild) }
                }
            }
        case .groups:
            let groups = DirectMessageInboxPolicy.conversations(
                in: model.visibleChannels, pinnedChannelIDs: model.pinnedDirectMessageIDs
            ).filter { $0.kind == .groupDirectMessage }
            destinations(
                "Invite to Group Chat", glassID: "groups", isEmpty: groups.isEmpty,
                emptyTitle: "No Group Chats", emptyMessage: "Group chats you’re in appear here."
            ) {
                ForEach(groups) { group in
                    row(group.name, detail: DirectMessageInboxPolicy.secondaryText(for: group)) {
                        DirectMessageAvatar(channel: group, size: InterfaceScale.metric(32), status: nil, animates: false)
                    } action: {
                        show(nil)
                        invite(.group(group))
                    }
                }
            }
        }
    }

    private func choice(_ title: LocalizedStringKey, symbol: String, page: Page, glassID: String) -> some View {
        Button { show(page) } label: {
            HStack(spacing: InterfaceScale.metric(12)) {
                Image(systemName: symbol)
                    .foregroundStyle(PadAccent.vivid)
                    .frame(width: InterfaceScale.metric(32))
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .font(.interface(.body))
            .padding(.horizontal, InterfaceScale.metric(14))
            .frame(minHeight: InterfaceScale.metric(48))
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID(glassID, in: glass)
    }

    private func card(_ glassID: String, @ViewBuilder content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: InterfaceScale.metric(24), style: .continuous)
        return VStack(spacing: 0, content: content)
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
            .glassEffectID(glassID, in: glass)
    }

    private func destinations(
        _ title: String, glassID: String, isEmpty: Bool, emptyTitle: LocalizedStringKey, emptyMessage: LocalizedStringKey,
        @ViewBuilder rows: () -> some View
    ) -> some View {
        card(glassID) {
            header(title, back: .choices)
            if !isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0, content: rows).padding(.bottom, InterfaceScale.metric(6))
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: UIScreen.appBounds.height * 0.42)
                .fixedSize(horizontal: false, vertical: true)
            } else if model.snapshot != nil {
                message(emptyTitle, symbol: "tray", emptyMessage)
            } else if model.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, InterfaceScale.metric(28))
            } else {
                message("Couldn’t Load", symbol: "exclamationmark.triangle", "Check your connection to Discord and try again.")
            }
        }
    }

    private func serverRow(_ guild: Guild) -> some View {
        let canInvite = model.serverInviteChannel(for: guild.id) != nil
        return row(guild.name, detail: canInvite ? nil : "You can’t create invites here") {
            GuildIconView(
                name: guild.name, iconURL: guild.iconURL, size: InterfaceScale.metric(32),
                cornerRadius: InterfaceScale.metric(10), animates: false
            )
        } action: {
            show(nil)
            invite(.server(guild))
        }
        .disabled(!canInvite)
        .opacity(canInvite ? 1 : 0.5)
    }

    private func row(
        _ name: String, detail: String?, @ViewBuilder icon: () -> some View, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: InterfaceScale.metric(12)) {
                icon().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.interface(.body)).lineLimit(1)
                    if let detail { Text(detail).font(.interface(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, InterfaceScale.metric(14))
            .frame(minHeight: InterfaceScale.metric(48))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func header(_ title: String, back: Page) -> some View {
        HStack(spacing: 0) {
            Button { show(back) } label: {
                Image(systemName: "chevron.left")
                    .fontWeight(.semibold)
                    .frame(width: InterfaceScale.metric(44), height: InterfaceScale.metric(44))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Text(title).font(.interface(.headline)).lineLimit(1)
            Spacer(minLength: InterfaceScale.metric(14))
        }
    }

    private func message(_ title: LocalizedStringKey, symbol: String, _ detail: LocalizedStringKey) -> some View {
        VStack(spacing: InterfaceScale.metric(6)) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
            Text(title).font(.interface(.headline))
            Text(detail).font(.interface(.callout)).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, InterfaceScale.metric(20))
        .padding(.top, InterfaceScale.metric(8))
        .padding(.bottom, InterfaceScale.metric(20))
        .accessibilityElement(children: .combine)
    }
}
