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
    @State private var avatar: UIImage?

    private enum Destination { case servers, messages, notifications, you }

    /// The Servers tab has these under its channel list; a call stays controllable from the other pages.
    @ViewBuilder private var callControls: some View {
        if let channel = model.activeVoiceChannel {
            VoiceSidebarControlPanel(model: model) {
                model.navigate(to: channel.id)
                compactColumn = .detail
            }
            .padding(.horizontal, 10)
        }
    }

    var body: some View {
        TabView(selection: selection) {
            Tab("Servers", systemImage: "square.stack.3d.up.fill", value: Destination.servers) {
                VStack(spacing: 0) {
                    PadTabsServerHeader(model: model).zIndex(1)
                    servers
                }
            }
            Tab("Messages", systemImage: "message.fill", value: Destination.messages) {
                PadTabsMessages(model: model) { compactColumn = .detail }
                    .safeAreaInset(edge: .bottom) { callControls }
            }
            Tab("Notifications", systemImage: "bell.fill", value: Destination.notifications) {
                VStack(spacing: 8) {
                    Text("Notifications").font(.title3.bold()).frame(height: 44)
                    InboxPopoverView(model: model, padFillsSpace: true).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background { SakuraCordThemeBackground() }
                .toolbarVisibility(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .bottom) { callControls }
                .onAppear { model.presentInbox() }
            }
            // The prominent role is the circle apart from the bar; choosing it opens the profile, not a page.
            Tab(value: Destination.you, role: .prominent) {
                Color.clear
            } label: {
                if let avatar {
                    Image(uiImage: avatar)
                } else {
                    Image(systemName: "person.crop.circle")
                }
                Text("You")
            }
        }
        .onChange(of: model.selectedGuildID, initial: true) { _, guildID in
            guard let guildID else { return }
            lastGuildID = guildID
            showsNotifications = false
        }
        .task(id: model.currentUser?.avatarURL) { avatar = await Self.circle(model.currentUser?.avatarURL) }
    }

    /// Follows the model, so a notification tap or a link lands on the matching tab.
    private var selection: Binding<Destination> {
        Binding {
            if showsNotifications { return .notifications }
            return model.selectedGuildID == nil && !model.showsFavorites ? .messages : .servers
        } set: { destination in
            switch destination {
            case .you:
                if let user = model.currentUser { model.padShowProfile(user) }
                return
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

    /// Tab bar items take a plain image, so the avatar is cut round and kept in its own colors.
    private static func circle(_ url: URL?) async -> UIImage? {
        guard let url, let data = try? await SharedMediaDataLoader.shared.data(for: url),
              let image = UIImage(data: data) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: 28, height: 28)
        return UIGraphicsImageRenderer(size: bounds.size).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            image.draw(in: bounds)
        }.withRenderingMode(.alwaysOriginal)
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
