import SakuraCordModels
import SwiftUI

/// Discord's Favorites tab: the channels the account favorited, across servers.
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
                        }
                    } label: {
                        Label(favorite.title, systemImage: favorite.channel.kind == .announcement ? "megaphone.fill" : "number")
                    }
                    .buttonStyle(.plain)
                    .pointerStyle(.link)
                    .contextMenu {
                        Button("Remove from Favorites", systemImage: "star.slash.fill") {
                            model.toggleFavorite(favorite.channel)
                        }
                    }
                }
                SidebarBottomScrollSpacer(height: bottomContentInset)
            } header: {
                Label("Favorites", systemImage: "star.fill")
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .padding(.top, ChatChromeMetrics.channelListTopPadding)
        .overlay {
            if model.favoriteChannelRows.isEmpty {
                ContentUnavailableView("No favorites", systemImage: "star", description: Text("Favorited channels appear here."))
                    .allowsHitTesting(false)
            }
        }
    }
}
