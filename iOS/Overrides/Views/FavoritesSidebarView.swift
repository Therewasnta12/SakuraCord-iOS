import SakuraCordModels
import SwiftUI

/// Discord's Favorites tab: favorited channels and conversations, across servers.
struct FavoritesSidebarView: View {
    let model: AppModel
    let bottomContentInset: CGFloat

    var body: some View {
        List {
            Section {
                ForEach(model.favoriteChannelRows, id: \.channel.id) { favorite in
                    Button {
                        if let guildID = favorite.channel.guildID {
                            model.navigate(to: guildID, linkedChannelID: favorite.channel.id)
                        } else {
                            model.navigate(to: favorite.channel.id)
                        }
                        // The drawer only closes itself when the selection changes, so reopening the current chat closes it here.
                        PadNavigationStyle.open(model, showing: favorite.channel.id) {
                            withAnimation(PadNavigationStyle.drawerAnimation) { PadLayout.forModel(model).drawerIsOpen = false }
                        }
                    } label: {
                        FavoriteRow(model: model, channel: favorite.channel, title: favorite.title)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .contextMenu {
                        Button("Remove from Favorites", systemImage: "star.slash.fill") {
                            model.toggleFavorite(favorite.channel)
                        }
                    }
                }
                SidebarBottomScrollSpacer(height: bottomContentInset)
            } header: {
                Label("Favorites", systemImage: "star.fill").padSectionHeaderPill()
            }
        }
        .padSidebarListStyle()
        .scrollContentBackground(.hidden)
        .listRowSeparator(.hidden)
        .listSectionSeparator(.hidden)
        .padding(.top, ChatChromeMetrics.channelListTopPadding)
        .overlay {
            if model.favoriteChannelRows.isEmpty {
                ContentUnavailableView(
                    "No favorites", systemImage: "star",
                    description: Text("Touch and hold a channel or conversation, then choose Add to Favorites.")
                )
                .allowsHitTesting(false)
            }
        }
    }
}

private struct FavoriteRow: View {
    let model: AppModel
    let channel: Channel
    let title: String

    var body: some View {
        let isMuted = model.isChannelMuted(channel)
        HStack(spacing: InterfaceScale.metric(10)) {
            Group {
                if channel.guildID == nil {
                    DirectMessageAvatar(channel: channel, size: InterfaceScale.metric(32), status: nil, animates: false)
                } else {
                    Image(systemName: ChannelIconPresentation.systemImage(for: channel.kind, isHidden: false))
                        .foregroundStyle(.secondary)
                        .frame(width: InterfaceScale.metric(32), height: InterfaceScale.metric(32))
                }
            }
            .opacity(isMuted ? 0.3 : 1)

            VStack(alignment: .leading, spacing: InterfaceScale.metric(2)) {
                Text(title)
                    .fontWeight(channel.unreadCount > 0 && !isMuted ? .semibold : .regular)
                    .foregroundStyle(isMuted ? Color.primary.opacity(0.3) : channel.unreadCount > 0 ? .primary : .secondary)
                    .lineLimit(1)
                if let server = model.snapshot?.guilds.first(where: { $0.id == channel.guildID })?.name {
                    Text(server)
                        .font(.interfaceSystem(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if channel.mentionCount > 0 {
                SidebarMentionBadge(count: channel.mentionCount)
            } else if channel.unreadCount > 0 {
                Circle()
                    .fill(.primary)
                    .frame(width: InterfaceScale.metric(7), height: InterfaceScale.metric(7))
                    .accessibilityLabel("Unread")
            }
        }
        .mentionBadgeMotion(channel.mentionCount)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
