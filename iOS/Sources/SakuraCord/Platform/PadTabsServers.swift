@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// The open server's banner, name and actions, standing above its channel list in the Tabs style.
struct PadTabsServerHeader: View {
    let model: AppModel
    let isCurrent: Bool

    private var guild: Guild? { model.snapshot?.guilds.first { $0.id == model.selectedGuildID } }

    var body: some View {
        let guild = guild
        VStack(spacing: 0) {
            if let banner = guild?.bannerURL {
                // The image only fills the frame, so a banner of any shape cannot widen the page.
                Color.clear
                    .frame(height: 96 + PadSafeArea.top)
                    .overlay {
                        AsyncImage(url: banner, transaction: Transaction(animation: .smooth(duration: 0.3))) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                Color.primary.opacity(0.06)
                            }
                        }
                    }
                    .clipShape(PanelCut())
                    .padding(.top, -PadSafeArea.top)
            }
            VStack(spacing: 10) {
                ZStack(alignment: .leading) {
                    HStack(spacing: 10) { title(guild) }
                        .id(guild?.id)
                        .transition(.opacity)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .animation(.smooth(duration: 0.25), value: guild?.id)
                // Only the names crossfade: the row moves at once with the channel list when a banner comes or goes.
                .geometryGroup()
                HStack(spacing: 8) {
                    // The button's room stays while the page is away, so the actions don't stretch during a switch.
                    if isCurrent { PadDirectMessageSearch(model: model) } else { Color.clear.frame(width: 44, height: 44) }
                    if let guild, !PadDirectMessageSearchState.shared.isActive { actions(guild) }
                }
                // Not a Spacer, which would take half the row from the buttons or the search field.
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.top, guild?.bannerURL == nil ? 18 : -10)
            .padding(.bottom, 4)
        }
        .task(id: model.selectedGuildID) {
            if let guildID = model.selectedGuildID { model.loadServerTagCard(guildID) }
        }
    }

    @ViewBuilder private func title(_ guild: Guild?) -> some View {
        if let guild {
            GuildIconView(name: guild.name, iconURL: guild.iconURL, size: 48, cornerRadius: 14)
                .clipShape(.rect(cornerRadius: 14))
        }
        VStack(alignment: .leading, spacing: 0) {
            Text(guild?.name ?? "Favorites").font(.title3.bold())
            if let guild, let count = model.serverTagCards.entries[guild.id]?.profile?.memberCount {
                Text("\(count) Members").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .layoutPriority(1)
    }

    /// Moderate takes the rest of the search button's row, and Settings is a circle like it.
    @ViewBuilder private func actions(_ guild: Guild) -> some View {
        let moderates = PadServerAdmin.Kind.moderation.isAvailable(in: guild.id, model: model)
        let manages = PadServerAdmin.Kind.settings.isAvailable(in: guild.id, model: model)
        if moderates || manages {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if moderates {
                        Button { open(.moderation, in: guild.id) } label: {
                            HStack(spacing: 6) {
                                PadGavelIcon()
                                Text("Moderate").font(.subheadline.weight(.medium)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Capsule())
                    }
                    if manages {
                        Button { open(.settings, in: guild.id) } label: {
                            Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .accessibilityLabel("Settings")
                    }
                }
            }
        }
    }

    private func open(_ kind: PadServerAdmin.Kind, in guildID: GuildID) {
        PadServerAdminPresentation.shared.session = PadServerAdmin(model: model, guildID: guildID, kind: kind)
    }
}

/// A banner less the rounded top of the panel the server's name sits on, which laps it by 20 points.
private nonisolated struct PanelCut: Shape {
    func path(in rect: CGRect) -> Path {
        let panel = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
            .path(in: CGRect(x: rect.minX, y: rect.maxY - 20, width: rect.width, height: 48))
        return Path(rect).subtracting(panel)
    }
}

/// The server rail laid on its side: a strip above the bottom bar that drags up into the full server list.
struct PadServerSwitcher: View {
    let rail: ServerRailView
    @State private var drag = ServerRailDragController()
    @State private var isExpanded = false
    @State private var isSearching = false
    @State private var query = ""
    @State private var openFolders: Set<GuildRailItem.RailIdentifier> = []
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var pull: CGFloat = 0
    @AppStorage("pad.tabs.serverGrid") private var showsGrid = false
    @AppStorage("pad.tabs.serversByName") private var sortsByName = false

    /// The strip under the grab handle, which grows with the interface scale.
    private static var collapsedHeight: CGFloat { handleSpace + PadStripMarker.tileWidth + 8 }
    /// The grab handle and the gap under it.
    private static let handleSpace: CGFloat = 22

    private var entries: [ServerRailGuildEntry] {
        rail.items.flatMap { item in
            switch item {
            case .guild(let entry): [entry]
            case .folder(let folder): folder.guildEntries
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let full = max(proxy.size.height - 32, Self.collapsedHeight)
            let height = min(max((isExpanded ? full : Self.collapsedHeight) - pull, Self.collapsedHeight), full)
            let travel = height - Self.collapsedHeight
            ZStack(alignment: .top) {
                // Always there, so it keeps its scroll position; gone before the list shows, on the way up and down.
                strip.padding(.top, Self.handleSpace)
                    .modifier(PadRampFade(value: travel, clear: 24, opaque: 0))
                    .allowsHitTesting(!isExpanded)
                    .accessibilityHidden(isExpanded)
                if isExpanded || travel > 24 {
                    list
                        .modifier(PadRampFade(value: travel, clear: 24, opaque: 140))
                        .transition(.asymmetric(
                            insertion: .opacity, removal: .opacity.animation(.easeIn(duration: 0.2))
                        ))
                }
                // Over the list, so its header blur reaches the panel's top edge.
                Capsule().fill(.tertiary).frame(width: 36, height: 5)
                    .frame(maxWidth: .infinity, minHeight: 20)
                    .contentShape(.rect)
                    .onTapGesture { expand(!isExpanded) }
                    .gesture(pulling)
                    .accessibilityLabel(isExpanded ? "Collapse Server List" : "Expand Server List")
                    .accessibilityAddTraits(.isButton)
                    // It draws last but still reads first.
                    .accessibilitySortPriority(1)
            }
            .frame(height: height, alignment: .top)
            // On the container, which outlives the strip and list swapping inside it.
            .simultaneousGesture(pulling, including: isExpanded ? .subviews : .all)
            .clipShape(.rect(cornerRadius: 28))
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            // Runs on past the strip to the screen's edge, so the list blurs out behind it and the bar.
            .background {
                PadEdgeBlur(edge: .bottom, hold: 0.6).padding(.top, -28).padding(.bottom, -110)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        // Only the expanded list types, so the strip stays behind the keyboard with the tab bar.
        .ignoresSafeArea(isExpanded ? [] : .keyboard, edges: .bottom)
        .onChange(of: isSearching) {
            withAnimation(.snappy) { PadDirectMessageSearchState.shared.isSearchingServers = isSearching }
        }
        .environment(drag)
    }

    /// Follows the finger, then settles open or closed by where the flick was heading.
    private var pulling: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($pull) { value, pull, _ in
                if abs(value.translation.height) > abs(value.translation.width) { pull = value.translation.height }
            }
            .onEnded { value in
                let travel = value.predictedEndTranslation
                guard abs(travel.height) > abs(travel.width), abs(travel.height) > 120 else { return }
                expand(travel.height < 0)
            }
    }

    private func expand(_ expands: Bool) {
        withAnimation(.snappy) {
            isExpanded = expands
            // In the same animation, as the list is still on screen while it closes.
            if !expands {
                isSearching = false
                query = ""
            }
        }
    }

    private func select(_ guildID: GuildID) {
        rail.selectGuild(guildID)
        expand(false)
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(rail.items) { item in
                    switch item {
                    case .guild(let entry): stripButton(entry)
                    case .folder(let folder):
                        let isOpen = openFolders.contains(folder.id)
                        // Closed, the folder speaks for its servers; open, each shows its own count.
                        let mentions = isOpen ? 0 : folder.mentionCount
                        Button { toggle(folder) } label: {
                            ServerRailBadgedIcon(mentionCount: mentions, badgeOffset: PadStripMarker.badgeOffset) {
                                folderIcon(folder, size: InterfaceScale.metric(44))
                                    .frame(width: InterfaceScale.metric(46), height: InterfaceScale.metric(46))
                            }
                                .frame(width: PadStripMarker.tileWidth, height: InterfaceScale.metric(46))
                                .overlay(alignment: .bottom) {
                                    PadStripMarker(isSelected: !isOpen && folder.containsSelectedGuild, isUnread: !isOpen && folder.hasUnreadGuild)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(folder.folder.name ?? "Folder")
                        .accessibilityValue(
                            mentions > 0 ? "\(mentions) unread mentions" : !isOpen && folder.hasUnreadGuild ? "Unread" : ""
                        )
                        if isOpen {
                            ForEach(folder.guildEntries) {
                                stripButton($0).transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
                            }
                        }
                    }
                }
                AddServerRailButton(createServer: rail.createServer, joinServer: rail.joinServer)
                    .frame(width: PadStripMarker.tileWidth)
                PadServerDiscoveryRailButton()
            }
            .frame(height: PadStripMarker.tileWidth)
        }
        .contentMargins(.horizontal, 14, for: .scrollContent)
        .scrollIndicators(.never)
        // Icons fade out at the strip's ends instead of being sliced by them.
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 20)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 20)
            }
        }
    }

    /// The rail's own row, which watches its server's entry itself.
    private func stripButton(_ entry: ServerRailGuildEntry) -> some View {
        ServerRailGuildItemView(
            entry: entry,
            selectGuild: rail.selectGuild,
            contextMenuActions: rail.contextMenuActions,
            loadsImageWhenOffscreen: true
        )
    }

    private var list: some View {
        ScrollView {
            if showsGrid {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 14) {
                    ForEach(matches(entries)) { gridCell($0) }
                }
                .padding(12)
            } else if sortsByName || !query.isEmpty {
                // Folders are part of your own order, so a sorted or searched list is flat.
                LazyVStack(spacing: 2) {
                    ForEach(matches(entries)) { row($0) }
                }
                .padding(.horizontal, 8)
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(rail.items) { item in
                        switch item {
                        case .guild(let entry): row(entry)
                        case .folder(let folder): folderRows(folder)
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .safeAreaBar(edge: .top) { listHeader }
        // No bar stands at the bottom, so the system draws no edge effect there.
        .contentMargins(.bottom, 24, for: .scrollContent)
        .overlay(alignment: .bottom) { PadEdgeBlur(edge: .bottom).frame(height: 32) }
    }

    private var listHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                button("Close", "xmark") { expand(false) }
                    .gesture(pulling)
                Text("Servers").font(.headline).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .contentShape(.rect)
                    .gesture(pulling)
                Menu {
                    Picker("View", selection: $showsGrid.animation(.snappy)) {
                        Label("List", systemImage: "list.bullet").tag(false)
                        Label("Grid", systemImage: "square.grid.2x2").tag(true)
                    }
                    Picker("Order", selection: $sortsByName.animation(.snappy)) {
                        Text("Your Order").tag(false)
                        Text("Name").tag(true)
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease").frame(width: 40, height: 40).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("View Options")
                button("Search Servers", "magnifyingglass") {
                    withAnimation(.snappy) { isSearching.toggle() }
                    query = ""
                }
            }
            if isSearching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search Servers", text: $query).autocorrectionDisabled()
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .glassEffect(.regular.interactive(), in: Capsule())
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, Self.handleSpace)
        .padding(.bottom, 4)
    }

    private func matches(_ entries: [ServerRailGuildEntry]) -> [ServerRailGuildEntry] {
        let found = query.isEmpty ? entries : entries.filter { name($0).localizedStandardContains(query) }
        return sortsByName ? found.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending } : found
    }

    /// The rail's unread pill, at a list row's leading edge.
    private func unreadPill(_ isUnread: Bool) -> some View {
        ServerRailSelectionIndicator(isSelected: false, isHovering: false, hasNotification: isUnread)
            .offset(x: -6)
            .accessibilityHidden(true)
    }

    private func activity(_ entry: ServerRailGuildEntry) -> String {
        guard let guild = entry.presentation?.guild else { return "" }
        if guild.mentionCount > 0 { return "\(guild.mentionCount) unread mentions" }
        return guild.unreadCount > 0 ? "Unread" : ""
    }

    private func name(_ entry: ServerRailGuildEntry) -> String {
        entry.presentation?.guild.name ?? "Unnamed Server"
    }

    private func button(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 40, height: 40).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(label)
    }

    private func icon(_ entry: ServerRailGuildEntry, size: CGFloat) -> some View {
        GuildIconView(
            name: name(entry), iconURL: entry.presentation?.guild.iconURL,
            size: size, cornerRadius: size / 2, animates: false
        )
        .clipShape(Circle())
    }

    /// Up to four of a folder's servers in a tile of the folder's colour.
    private func folderIcon(_ folder: ServerRailFolderEntry, size: CGFloat) -> some View {
        let color = folder.folder.colorHex.map { Color(hex: $0) } ?? Color.secondary
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(size * 0.38), spacing: 2), count: 2), spacing: 2) {
            ForEach(folder.guildEntries.prefix(4)) { icon($0, size: size * 0.38) }
        }
        .frame(width: size, height: size)
        .background(color.opacity(0.3), in: .rect(cornerRadius: size * 0.3))
        .accessibilityHidden(true)
    }

    private func toggle(_ folder: ServerRailFolderEntry) {
        withAnimation(.snappy) { _ = openFolders.remove(folder.id) ?? openFolders.insert(folder.id).memberAfterInsert }
    }

    @ViewBuilder private func row(_ entry: ServerRailGuildEntry) -> some View {
        Button { select(entry.id) } label: {
            HStack(spacing: 12) {
                icon(entry, size: 40)
                Text(name(entry)).lineLimit(1)
                Spacer(minLength: 0)
                if let mentions = entry.presentation?.guild.mentionCount, mentions > 0 {
                    SidebarMentionBadge(count: mentions)
                }
            }
            .padding(8)
            .background(entry.isSelected ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
            .overlay(alignment: .leading) { unreadPill((entry.presentation?.guild.unreadCount ?? 0) > 0) }
        }
        .buttonStyle(.plain)
        .accessibilityValue(activity(entry))
        .accessibilityAddTraits(entry.isSelected ? .isSelected : [])
        .contextMenu {
            if let guild = entry.presentation?.guild {
                if rail.contextMenuActions.canInvite(guild) {
                    Button("Invite People", systemImage: "person.badge.plus") { rail.contextMenuActions.invite(guild) }
                }
                if guild.unreadCount > 0 {
                    Button("Mark as Read", systemImage: "checkmark") { rail.contextMenuActions.markRead(guild.id) }
                }
            }
        }
    }

    private func gridCell(_ entry: ServerRailGuildEntry) -> some View {
        Button { select(entry.id) } label: {
            VStack(spacing: 4) {
                ServerRailBadgedIcon(mentionCount: entry.presentation?.guild.mentionCount ?? 0, badgeOffset: 0) {
                    icon(entry, size: 52)
                        .padding(3)
                        .overlay { if entry.isSelected { Circle().strokeBorder(PadAccent.vivid, lineWidth: 2) } }
                }
                Text(name(entry)).font(.caption2).lineLimit(1)
            }
            .overlay(alignment: .bottom) {
                PadStripMarker(isSelected: false, isUnread: (entry.presentation?.guild.unreadCount ?? 0) > 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(activity(entry))
        .accessibilityAddTraits(entry.isSelected ? .isSelected : [])
    }

    @ViewBuilder private func folderRows(_ folder: ServerRailFolderEntry) -> some View {
        let isOpen = openFolders.contains(folder.id)
        Button { toggle(folder) } label: {
            HStack(spacing: 12) {
                folderIcon(folder, size: 40)
                Text(folder.folder.name ?? "Folder").lineLimit(1)
                Spacer(minLength: 0)
                if folder.mentionCount > 0 { SidebarMentionBadge(count: folder.mentionCount) }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .padding(8)
            .contentShape(.rect)
            .overlay(alignment: .leading) { unreadPill(!isOpen && folder.hasUnreadGuild) }
        }
        .buttonStyle(.plain)
        .accessibilityValue(!isOpen && folder.hasUnreadGuild && folder.mentionCount == 0 ? "Unread" : "")
        if isOpen {
            ForEach(folder.guildEntries) { row($0).padding(.leading, 24) }
        }
    }
}
