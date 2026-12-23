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

/// The server rail laid on its side: the strip floating above the bottom bar.
struct PadServerSwitcher: View {
    let rail: ServerRailView
    @State private var drag = ServerRailDragController()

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
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    if let favorites = rail.favorites {
                        Button(action: favorites.select) {
                            Image(systemName: favorites.isSelected ? "star.fill" : "star")
                                .font(.title3)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 8)
                        .accessibilityLabel("Favorites")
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
                .frame(height: 50)
            }
            .scrollIndicators(.never)
        }
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .environment(drag)
    }
}
