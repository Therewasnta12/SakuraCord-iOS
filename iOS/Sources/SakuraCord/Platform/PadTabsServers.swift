@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// The open server's banner, name and actions, standing above its channel list in the Tabs style.
struct PadTabsServerHeader: View {
    let model: AppModel

    private var guild: Guild? { model.snapshot?.guilds.first { $0.id == model.selectedGuildID } }

    var body: some View {
        let guild = guild
        let banner = guild?.bannerURL
        VStack(spacing: 0) {
            if let banner {
                Color.clear
                    .frame(height: 96)
                    .background {
                        AsyncImage(url: banner) { $0.resizable().scaledToFill() } placeholder: { Color.primary.opacity(0.06) }
                            .ignoresSafeArea(.container, edges: .top)
                    }
                    .clipped()
            }
            HStack(spacing: 10) {
                if !PadDirectMessageSearchState.shared.isActive {
                    title(guild)
                    Spacer(minLength: 0)
                    PadServerAdminButtons(model: model)
                    if let guild, model.serverInviteChannel(for: guild.id) != nil {
                        Button { model.presentServerInviteCreation(for: guild) } label: {
                            Image(systemName: "person.badge.plus").font(.title3).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .accessibilityLabel("Invite People")
                    }
                }
                PadDirectMessageSearch(model: model)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.background, in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
            .padding(.top, banner == nil ? 0 : -24)
        }
        .task(id: model.selectedGuildID) {
            if let guildID = model.selectedGuildID { model.loadServerTagCard(guildID) }
        }
    }

    @ViewBuilder private func title(_ guild: Guild?) -> some View {
        if let guild {
            GuildIconView(name: guild.name, iconURL: guild.iconURL, size: 44, cornerRadius: 12)
        }
        VStack(alignment: .leading, spacing: 0) {
            Text(guild?.name ?? "Favorites").font(.title3.bold()).lineLimit(1)
            if let guild, let count = model.serverTagCards.entries[guild.id]?.profile?.memberCount {
                Text("\(count) Members").font(.footnote).foregroundStyle(.secondary)
            }
        }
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
    @AppStorage("pad.tabs.serverGrid") private var showsGrid = false
    @AppStorage("pad.tabs.serversByName") private var sortsByName = false

    private var entries: [ServerRailGuildEntry] {
        rail.items.flatMap { item in
            switch item {
            case .guild(let entry): [entry]
            case .folder(let folder): folder.guildEntries
            }
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            Capsule().fill(.tertiary).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity, minHeight: 12)
                .contentShape(.rect)
                .onTapGesture { expand(!isExpanded) }
                .accessibilityLabel(isExpanded ? "Collapse Server List" : "Expand Server List")
                .accessibilityAddTraits(.isButton)
            if isExpanded {
                list
            } else {
                strip
            }
        }
        .padding(.vertical, 6)
        .frame(maxHeight: isExpanded ? .infinity : nil, alignment: .top)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        // Runs on past the strip to the screen's edge, so the list blurs out behind it and the bar.
        .background {
            PadEdgeBlur(edge: .bottom, hold: 0.6).padding(.top, -28).padding(.bottom, -110)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
            let travel = value.translation
            guard abs(travel.height) > abs(travel.width), abs(travel.height) > 40 else { return }
            // An open list scrolls by the same drag, so only its header closes it.
            if !isExpanded, travel.height < 0 { expand(true) }
            if isExpanded, travel.height > 0, value.startLocation.y < 80 { expand(false) }
        })
        .environment(drag)
    }

    private func expand(_ expands: Bool) {
        if !expands {
            isSearching = false
            query = ""
        }
        withAnimation(.snappy) { isExpanded = expands }
    }

    private func select(_ guildID: GuildID) {
        rail.selectGuild(guildID)
        expand(false)
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                if let favorites = rail.favorites {
                    Button(action: favorites.select) {
                        Image(systemName: favorites.isSelected ? "star.fill" : "star")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Favorites")
                    .overlay(alignment: .bottom) { PadStripMarker(isSelected: favorites.isSelected) }
                }
                ForEach(entries) { entry in
                    if let presentation = entry.presentation {
                        GuildRailButton(
                            presentation: presentation,
                            isSelected: entry.isSelected,
                            contextMenuActions: rail.contextMenuActions,
                            loadsImageWhenOffscreen: true
                        ) { rail.selectGuild(entry.id) }
                    }
                }
                AddServerRailButton(createServer: rail.createServer, joinServer: rail.joinServer)
                PadServerDiscoveryRailButton()
            }
            .frame(height: 60)
        }
        .contentMargins(.horizontal, 6, for: .scrollContent)
        .scrollIndicators(.never)
    }

    private var list: some View {
        VStack(spacing: 8) {
            ZStack {
                Text("Servers").font(.headline)
                HStack(spacing: 8) {
                    button("Close", "xmark") { expand(false) }
                    Spacer()
                    button(showsGrid ? "Show as List" : "Show as Grid", showsGrid ? "list.bullet" : "square.grid.2x2") {
                        showsGrid.toggle()
                    }
                    button(sortsByName ? "Use Your Order" : "Sort by Name", sortsByName ? "textformat" : "arrow.up.arrow.down") {
                        sortsByName.toggle()
                    }
                    button("Search Servers", "magnifyingglass") {
                        isSearching.toggle()
                        query = ""
                    }
                }
            }
            .padding(.horizontal, 12)
            if isSearching {
                TextField("Search", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 16)
            }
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
        }
    }

    private func matches(_ entries: [ServerRailGuildEntry]) -> [ServerRailGuildEntry] {
        let found = query.isEmpty ? entries : entries.filter { name($0).localizedStandardContains(query) }
        return sortsByName ? found.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending } : found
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
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(entry.isSelected ? .isSelected : [])
    }

    private func gridCell(_ entry: ServerRailGuildEntry) -> some View {
        Button { select(entry.id) } label: {
            VStack(spacing: 4) {
                icon(entry, size: 52)
                    .padding(3)
                    .overlay { if entry.isSelected { Circle().strokeBorder(PadAccent.vivid, lineWidth: 2) } }
                Text(name(entry)).font(.caption2).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(entry.isSelected ? .isSelected : [])
    }

    @ViewBuilder private func folderRows(_ folder: ServerRailFolderEntry) -> some View {
        let isOpen = openFolders.contains(folder.id)
        Button {
            withAnimation(.snappy) { _ = openFolders.remove(folder.id) ?? openFolders.insert(folder.id).memberAfterInsert }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.2x2.fill").frame(width: 40, height: 40)
                    .background(.quaternary, in: Circle())
                Text(folder.folder.name ?? "Folder").lineLimit(1)
                Spacer(minLength: 0)
                if folder.mentionCount > 0 { SidebarMentionBadge(count: folder.mentionCount) }
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        if isOpen {
            ForEach(folder.guildEntries) { row($0).padding(.leading, 24) }
        }
    }
}
