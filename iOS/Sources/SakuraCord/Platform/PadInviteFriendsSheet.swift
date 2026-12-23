import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

enum PadInviteTarget: Identifiable {
    case server(Guild)
    case group(Channel)

    var id: String {
        switch self {
        case .server(let guild): "server-\(guild.id)"
        case .group(let group): "group-\(group.id)"
        }
    }

    var name: String {
        switch self {
        case .server(let guild): guild.name
        case .group(let group): group.name
        }
    }
}

/// Picks friends to invite: a server's link goes to each as a direct message, and a group adds them straight away.
struct PadInviteFriendsSheet: View {
    let model: AppModel
    let target: PadInviteTarget
    let showLinks: (Guild) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// One link serves everyone invited while the sheet is open.
    @State private var link: CreatedServerInvite?
    @State private var sendingID: UserID?
    @State private var invitedIDs: Set<UserID> = []
    /// Kept so that retrying a friend resends the same message instead of adding another.
    @State private var nonces: [UserID: String] = [:]
    @State private var error: String?
    /// Ranked once, so that rows never move under a finger about to tap Invite.
    @State private var mostUsedIDs: [UserID] = []

    var body: some View {
        let memberIDs = groupMemberIDs
        let friends = model.friends.projection(for: .all, query: query).sections
            .flatMap(\.members).compactMap { model.friends.row(for: $0.user.id) }
            .filter { !memberIDs.contains($0.id) || invitedIDs.contains($0.id) }
        let mostUsed = query.isEmpty ? mostUsedIDs.compactMap { id in friends.first { $0.id == id } } : []
        let others = friends.filter { !mostUsed.contains($0) }
        NavigationStack {
            List {
                Group {
                    if let error { Text(error).font(.callout).foregroundStyle(.red) }
                    if !mostUsed.isEmpty {
                        Section("Most Used") { ForEach(mostUsed) { friend in row(friend) } }
                    }
                    if !others.isEmpty {
                        Section(query.isEmpty ? "All Friends" : "Results") { ForEach(others) { friend in row(friend) } }
                    }
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .padThemedPage()
            .overlay {
                if friends.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView("No Friends to Invite", systemImage: "person.2")
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Friends")
            .navigationTitle("Invite to \(target.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                if case .server(let guild) = target {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Invite Links", systemImage: "link") {
                            showLinks(guild)
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            model.loadRelationshipsIfNeeded(for: .all)
            await model.loadDiscordEmojiSettings()
            mostUsedIDs = rankedFriendIDs()
        }
    }

    /// The friends whose direct messages score highest in Discord's synced usage history.
    private func rankedFriendIDs() -> [UserID] {
        let friendIDs = model.snapshot?.friendUserIDs ?? []
        let memberIDs = groupMemberIDs
        let scored = (model.snapshot?.channels ?? []).compactMap { channel -> (id: UserID, score: Int)? in
            guard channel.kind == .directMessage, let id = channel.recipients.first?.id,
                  friendIDs.contains(id), !memberIDs.contains(id),
                  let score = model.discordGuildAndChannelUsageScores[channel.id.description], score > 0
            else { return nil }
            return (id, score)
        }
        return scored.sorted { $0.score > $1.score }.prefix(5).map(\.id)
    }

    private var groupMemberIDs: Set<UserID> {
        guard case .group(let group) = target else { return [] }
        return Set(model.snapshot?.channels.first { $0.id == group.id }?.recipients.map(\.id) ?? [])
    }

    private func row(_ friend: FriendRow) -> some View {
        let isInvited = invitedIDs.contains(friend.id)
        return HStack(spacing: 12) {
            AvatarView(name: friend.name, url: friend.user.avatarURL, size: 36, animates: false)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(friend.name).lineLimit(1)
                Text(friend.user.username).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if sendingID == friend.id {
                ProgressView()
            } else {
                Button(isInvited ? "Invited" : "Invite") {
                    Task { await invite(friend) }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(PadAccent.vivid)
                .disabled(isInvited || sendingID != nil)
                .accessibilityLabel(isInvited ? "Invited \(friend.name)" : "Invite \(friend.name)")
            }
        }
    }

    private func invite(_ friend: FriendRow) async {
        guard sendingID == nil else { return }
        sendingID = friend.id
        error = nil
        defer { sendingID = nil }
        let session = model.accountSession()
        do {
            switch target {
            case .server(let guild):
                let link = try await inviteLink(for: guild, session)
                guard model.isCurrentAccountSession(session) else { return }
                let nonce = nonces[friend.id] ?? ClientNonce.make()
                nonces[friend.id] = nonce
                guard await model.sendProfileMessage(to: friend.id, content: link.reference.url.absoluteString, nonce: nonce) else {
                    error = "Couldn’t send the invite to \(friend.name)."
                    return
                }
            case .group(let group):
                try await session.provider.addGroupDirectMessageRecipient(friend.id, to: group.id)
            }
            invitedIDs.insert(friend.id)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func inviteLink(for guild: Guild, _ session: AppModelAccountSession) async throws -> CreatedServerInvite {
        if let link { return link }
        guard let channel = model.serverInviteChannel(for: guild.id) else { throw ServerInviteError.unavailable }
        let created = try await session.provider.createServerInvite(
            in: channel.id, guildID: guild.id, settings: ServerInviteSettings()
        )
        try? await session.database?.saveCreatedInvite(created)
        link = created
        return created
    }
}
