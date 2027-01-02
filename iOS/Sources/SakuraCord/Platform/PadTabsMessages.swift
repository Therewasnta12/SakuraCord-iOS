@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// The Tabs style's Messages page: the same conversations as the sidebar's list, laid out on their own.
struct PadTabsMessages: View {
    let model: AppModel
    let isCurrent: Bool
    /// Shows the conversation column, which a row that is already selected would not do by itself.
    let openDetail: (ChannelID?) -> Void
    @Environment(\.scenePhase) private var scenePhase

    private var conversations: [Channel] {
        DirectMessageInboxPolicy.conversations(
            in: model.snapshot?.channels ?? [], pinnedChannelIDs: model.pinnedDirectMessageIDs
        )
    }

    var body: some View {
        List {
                PadFriendActivityRow(model: model, calls: voiceCards)
                // From every channel: the model's own list is empty while a server is still selected.
                let requests = model.snapshot?.channels.count { $0.messageRequest != nil } ?? 0
                if requests > 0 {
                    Button("Message Requests (\(requests))", systemImage: "envelope") {
                        model.openMessageRequests()
                        openDetail(nil)
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(conversations) { row($0) }
                if !model.favoriteChannelRows.isEmpty {
                    Section("Favorites") {
                        ForEach(model.favoriteChannelRows, id: \.channel.id) { favorite in
                            Button(favorite.title, systemImage: "star.fill") {
                                model.navigate(to: favorite.channel.id)
                                openDetail(favorite.channel.id)
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // A DM opened from here may not redraw its row before the app closes.
        .onChange(of: scenePhase) { conversations.forEach(savePreview) }
        .scrollDismissesKeyboard(.immediately)
        .environment(\.defaultMinListRowHeight, 0)
        // Room for the Invite button, so it never covers the last conversation.
        .contentMargins(.bottom, 56, for: .scrollContent)
        // The list runs under the header and blurs out there.
        .safeAreaInset(edge: .top, spacing: 0) {
            header
                .padding(.vertical, 6)
                .background { PadEdgeBlur(edge: .top, hold: 0.8).padding(.bottom, -6).ignoresSafeArea() }
        }
        .modifier(PadInviteMenuHost(model: model, isMessagesPage: true))
    }

    /// Calls and voice channels with someone to join, from the voice states already held.
    private var voiceCards: [PadVoiceCard] {
        let friends = Dictionary(grouping: model.friends.onlineFriendRows) { model.voiceStates[$0.user.id]?.channelID }
        let calls = model.privateCallsByChannel.filter { !$0.value.isUnavailable }
        let ids = Set(calls.keys).union(friends.keys.compactMap(\.self))
        return (model.snapshot?.channels ?? []).filter { ids.contains($0.id) }.map { channel in
            let present = friends[channel.id] ?? []
            let isDirect = channel.guildID == nil
            return PadVoiceCard(
                id: channel.id,
                title: isDirect ? channel.name : present.map(\.name).joined(separator: ", "),
                subtitle: isDirect ? DirectMessageInboxPolicy.callStatus(for: calls[channel.id]) ?? "In call" : channel.name,
                avatarURL: present.first?.user.avatarURL ?? channel.recipients.first?.avatarURL
            ) {
                model.navigate(to: channel.id)
                openDetail(channel.id)
            }
        }
    }

    private var header: some View {
        let isSearching = PadDirectMessageSearchState.shared.isActive
        return ZStack {
            if !isSearching { Text("Messages").font(.title3.bold()) }
            HStack(alignment: .top, spacing: 8) {
                if !isSearching {
                    circle("Friends", "person.2.fill", badge: model.incomingFriendRequestCount) {
                        model.openFriends()
                        openDetail(nil)
                    }
                    Spacer()
                }
                // The button's room stays while the page is away, so its neighbours don't shift during a switch.
                if isCurrent { PadDirectMessageSearch(model: model, messagesOnly: true) } else { Color.clear.frame(width: 44, height: 44) }
                if !isSearching {
                    circle("New Message", "square.and.pencil") { model.presentQuickSwitcher() }
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, isSearching ? 4 : 16)
    }

    private func circle(_ label: String, _ symbol: String, badge: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .overlay(alignment: .topTrailing) { if badge > 0 { SidebarMentionBadge(count: badge) } }
        .accessibilityLabel(label)
    }

    private func row(_ channel: Channel) -> some View {
        let member = DirectMessageInboxPolicy.recipientMember(for: channel, membersByID: model.membersByID)
        // The member store follows the selected server, so a friend's presence comes from the same place as their card.
        let presence = channel.kind == .directMessage
            ? channel.recipients.first.flatMap { model.friends.row(for: $0.id)?.presence } : nil
        let isMuted = model.isChannelMuted(channel)
        let isPinned = model.pinnedDirectMessageIDs.contains(channel.id)
        return Button {
            model.recordForwardDestinationVisit(channel.id)
            model.navigate(to: channel.id)
            openDetail(channel.id)
        } label: {
            HStack(spacing: 12) {
                DirectMessageAvatar(
                    channel: channel, size: 40,
                    status: channel.kind == .directMessage ? presence?.status ?? member?.status ?? .offline : nil,
                    isMobile: presence?.showsMobileIndicator ?? member?.showsMobileIndicator ?? false,
                    animates: false
                )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(channel.name).font(.callout).fontWeight(channel.unreadCount > 0 && !isMuted ? .semibold : .regular)
                        if isMuted { Image(systemName: "bell.slash.fill").font(.caption).accessibilityLabel("Muted") }
                        if isPinned { Image(systemName: "pin.fill").font(.caption).accessibilityLabel("Pinned") }
                    }
                    Text(preview(channel, member: member)).font(.footnote).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(age(channel.lastActivityDate)).font(.caption).foregroundStyle(.secondary)
                    if channel.mentionCount > 0 { SidebarMentionBadge(count: channel.mentionCount) }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .contextMenu {
            if channel.kind == .groupDirectMessage {
                Button("Add Friends", systemImage: "person.badge.plus") { model.presentGroupDirectMessageEditor(for: channel.id) }
            }
        }
        // The first button declared sits furthest right.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if channel.kind == .groupDirectMessage {
                Button("Leave Group", systemImage: "trash") { model.presentLeaveGroupDirectMessage(for: channel.id) }
                    .tint(.red)
            } else if model.offersCloseDirectMessage(channel) {
                Button("Close Conversation", systemImage: "trash") { model.closeDirectMessage(channel) }
                    .tint(.red)
            }
            Button(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "bell.fill" : "bell.slash.fill") {
                model.setChannelMute(!isMuted, until: nil, for: channel)
            }
            .tint(.blue)
            Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash.fill" : "pin.fill") {
                model.toggleDirectMessagePin(channel.id)
            }
            .tint(.orange)
        }
        .labelStyle(.iconOnly)
    }

    /// Previews come from loaded or previously saved messages, so showing the list asks Discord for nothing.
    private func preview(_ channel: Channel, member: Member?) -> String {
        let isSuppressed = channel.kind == .directMessage
            && channel.recipients.first.map { model.userSuppressionReason($0.id) != nil } == true
        if !isSuppressed, let accountID = model.activeAccountID {
            savePreview(channel)
            if let line = PadDMPreviews.line(for: channel.id, accountID: accountID) { return line }
        }
        if channel.kind == .groupDirectMessage { return "\(channel.recipients.count + 1) members" }
        return DirectMessageInboxPolicy.secondaryText(for: channel, member: member) ?? ""
    }

    private func savePreview(_ channel: Channel) {
        // Not while logging out or switching, which would save lines back under an account being cleared.
        guard !model.accountTransitionIsActive, let accountID = model.activeAccountID,
              let message = model.messageCache[channel.id]?.last else { return }
        var line: String?
        if !message.content.isEmpty || !message.attachments.isEmpty {
            // The notification text already hides spoilers and names mentions and emoji.
            let text = NotificationContentPresentation.previewText(message: message, mentionLabel: nil)
            line = message.author.id == model.currentUser?.id ? "You: \(text)" : text
        }
        PadDMPreviews.save(line, for: channel.id, accountID: accountID)
    }

    private func age(_ date: Date) -> String {
        Duration.seconds(max(0, Date.now.timeIntervalSince(date)))
            .formatted(.units(allowed: [.weeks, .days, .hours, .minutes], width: .narrow, maximumUnitCount: 1))
    }
}
