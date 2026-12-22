@testable import SakuraCordCore
import DiscordProtocol
import Foundation
import Observation
import SakuraCordModels

enum PadServerAboutTab: String, CaseIterable {
    case media = "Media", messages = "Messages", pins = "Pins", threads = "Threads", forums = "Forums"
    case members = "Members", links = "Links", files = "Files"

    /// The tabs that can hold something for a channel, or for the whole server without one.
    static func available(in channel: Channel?) -> [Self] {
        allCases.filter { tab in
            switch (tab, channel?.kind) {
            case (.threads, .forum), (.threads, .voice): false
            case (.forums, nil), (.forums, .forum): true
            case (.forums, _): false
            default: true
            }
        }
    }

    /// What this tab asks message search for; nil when it lists something else.
    var searchFilters: MessageSearchFilters? {
        switch self {
        case .media: .init(contentTypes: [.image, .video])
        case .messages: .init()
        case .pins: .init(pinned: true)
        case .links: .init(contentTypes: [.link])
        case .files: .init(contentTypes: [.file])
        case .threads, .forums, .members: nil
        }
    }
}

/// Loads one tab of the About page. It keeps its own state because the workspace's search and
/// thread browser belong to the selected server, and this page can open for any other.
@Observable
final class PadServerAboutLoader {
    struct Request: Hashable {
        var channelID: ChannelID?
        var tab: PadServerAboutTab
        var text: String
    }

    private(set) var request: Request?
    private(set) var messages: [Message] = []
    private(set) var threads: [ForumPost] = []
    private(set) var members: [Member] = []
    /// Threads that messages were found in, which the server's channel list leaves out.
    private(set) var foundChannels: [ChannelID: Channel] = [:]
    private(set) var nextOffset: Int?
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?

    @ObservationIgnored let model: AppModel
    @ObservationIgnored let guild: Guild

    init(model: AppModel, guild: Guild) {
        self.model = model
        self.guild = guild
    }

    /// The server's channels the reader can open, in sidebar order.
    var channels: [Channel] {
        let basis = model.conversationPermissionBasis(for: guild.id)
        return (model.snapshot?.channels ?? [])
            .filter { channel in
                channel.guildID == guild.id
                    && [.text, .announcement, .forum, .voice].contains(channel.kind)
                    && model.conversationAccess(for: channel, permissionBasis: basis).isReadable
            }
            .sorted { ($0.categoryPosition, $0.position, $0.id) < ($1.categoryPosition, $1.position, $1.id) }
    }

    func load(_ request: Request) async {
        self.request = request
        messages = []
        threads = []
        members = []
        foundChannels = [:]
        nextOffset = nil
        isLoading = true
        if !request.text.isEmpty {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
        }
        await fetch(request, offset: 0)
    }

    func loadMore() async {
        guard let request, let nextOffset, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await fetch(request, offset: nextOffset)
    }

    private func fetch(_ request: Request, offset: Int) async {
        errorMessage = nil
        let session = model.accountSession()
        do {
            if var filters = request.tab.searchFilters {
                filters.channelIDs = request.channelID.map { [$0] } ?? []
                let query = MessageSearchQuery(
                    scope: .guild(guild.id), content: request.text, filters: filters, offset: offset
                )
                if !query.isEmpty {
                    let page = try await session.provider.searchMessages(query)
                    guard isCurrent(request, session) else { return }
                    append(page, offset: offset)
                }
            } else if request.tab == .members {
                try await loadMembers(request, session: session)
            } else if let channelID = request.channelID {
                try await loadThreads(request, in: channelID, offset: offset, session: session)
            } else if request.tab == .threads {
                await loadActiveThreads(request, session: session)
            }
        } catch {
            guard isCurrent(request, session) else { return }
            DiscordAPIDiagnosticStore.shared.recordClientFailure(error)
            errorMessage = error.localizedDescription
        }
        if isCurrent(request, session) { isLoading = false }
    }

    private func isCurrent(_ request: Request, _ session: AppModelAccountSession) -> Bool {
        !Task.isCancelled && self.request == request && model.isCurrentAccountSession(session)
    }

    private func append(_ page: MessageSearchPage, offset: Int) {
        for channel in page.channels { foundChannels[channel.id] = channel }
        // A message sent since the last page shifts the offsets, which repeats a result.
        let known = Set(messages.map(\.id))
        messages += page.messages.filter { message in
            // A found thread carries its parent as its category.
            let parentID = foundChannels[message.channelID]?.categoryID
            return !known.contains(message.id)
                && ![message.channelID, parentID].compactMap(\.self).contains {
                    model.inboxRequiresAgeAgreement(channelID: $0, guildID: guild.id)
                }
        }.map(model.applyingSensitiveContentFilters(to:))
        let next = offset + MessageSearchQuery.pageSize
        nextOffset = next < page.totalResults && next <= MessageSearchQuery.maximumOffset ? next : nil
    }

    private func loadThreads(
        _ request: Request, in channelID: ChannelID, offset: Int, session: AppModelAccountSession
    ) async throws {
        if offset == 0, request.text.isEmpty {
            let active = await session.provider.activeThreads(in: channelID)
            guard isCurrent(request, session) else { return }
            append(active, in: channelID)
        }
        let page = try await session.provider.threadBrowserPage(
            in: channelID,
            query: ThreadBrowserQuery(scope: request.text.isEmpty ? .archived(offset: offset) : .search(request.text))
        )
        guard isCurrent(request, session) else { return }
        append(page.posts, in: channelID)
        nextOffset = page.hasMore ? page.nextOffset : nil
    }

    /// Discord lists older threads one channel at a time, so the whole server shows only active ones.
    private func loadActiveThreads(_ request: Request, session: AppModelAccountSession) async {
        for channel in channels where channel.kind == .text || channel.kind == .announcement {
            let active = await session.provider.activeThreads(in: channel.id)
            guard isCurrent(request, session) else { return }
            append(active.filter {
                request.text.isEmpty || $0.thread.name.localizedStandardContains(request.text)
            }, in: channel.id)
        }
        threads.sort(by: ThreadBrowserSections.newestActivityFirst)
    }

    /// Leaves out private threads the reader cannot open, as the thread browser does.
    private func append(_ posts: [ForumPost], in parentID: ChannelID) {
        guard let parent = model.knownRootChannel(parentID),
              let permissions = model.effectiveMessagePermissions(in: parent),
              let currentUserID = model.currentUser?.id
        else { return }
        let known = Set(threads.map(\.id))
        threads += posts.filter { post in
            !known.contains(post.id) && ThreadActionPolicy(
                thread: post.thread, currentUserID: currentUserID,
                parentPermissions: permissions, parentKind: parent.kind
            ).canRead
        }
    }

    /// Discord sends members only for a name, so without one this lists those already known.
    private func loadMembers(_ request: Request, session: AppModelAccountSession) async throws {
        let roles = try await session.provider.roles(in: guild.id)
        let found = if request.text.isEmpty {
            Array((model.membersByGuildID[guild.id] ?? [:]).merging(
                (model.memberListsByGuildID[guild.id] ?? []).map { ($0.id, $0) }, uniquingKeysWith: { $1 }
            ).values)
        } else {
            try await session.provider.searchMembers(in: guild.id, query: request.text, limit: 100)
        }
        guard isCurrent(request, session) else { return }
        let channel = request.channelID.flatMap(model.knownRootChannel)
        members = found
            .filter { member in channel.map { canView($0, member: member, roles: roles) } ?? true }
            .sorted { $0.user.displayName.localizedStandardCompare($1.user.displayName) == .orderedAscending }
    }

    private func canView(_ channel: Channel, member: Member, roles: [GuildRole]) -> Bool {
        // The resolver reads the current user's standing from the guild, so give it this member's.
        var guild = guild
        guild.isOwnedByCurrentUser = guild.ownerID == member.id
        guild.currentUserPermissions = nil
        let permissions = ConversationPermissionResolver.effectivePermissions(
            guild: guild, channel: channel, currentUserID: member.id, currentMember: member,
            roles: roles, currentRoleIDs: Set(member.roleIDs)
        )
        return (permissions ?? 0) & DiscordPermissionBits.viewChannel != 0
    }
}
