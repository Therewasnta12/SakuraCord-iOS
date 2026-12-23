@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// The Tabs style's Messages page: the same conversations as the sidebar's list, laid out on their own.
struct PadTabsMessages: View {
    let model: AppModel
    /// Shows the conversation column, which a row that is already selected would not do by itself.
    let openDetail: () -> Void
    @State private var query = ""

    private var conversations: [Channel] {
        let all = DirectMessageInboxPolicy.conversations(
            in: model.snapshot?.channels ?? [], pinnedChannelIDs: model.pinnedDirectMessageIDs
        )
        return query.isEmpty ? all : all.filter { $0.name.localizedStandardContains(query) }
    }

    var body: some View {
        VStack(spacing: 8) {
            header
            TextField("\(Image(systemName: "magnifyingglass")) Search", text: $query)
                .autocorrectionDisabled()
                .padding(.horizontal, 16)
                .frame(height: 44)
                .glassEffect(.regular.interactive(), in: Capsule())
                .padding(.horizontal, 16)
            List {
                if query.isEmpty {
                    PadFriendActivityRow(model: model, calls: voiceCards)
                    if !model.messageRequestChannels.isEmpty {
                        Button("Message Requests (\(model.messageRequestChannels.count))", systemImage: "envelope") {
                            model.openMessageRequests()
                            openDetail()
                        }
                        .listRowBackground(Color.clear)
                    }
                }
                ForEach(conversations) { row($0) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .background { SakuraCordThemeBackground() }
        .toolbarVisibility(.hidden, for: .navigationBar)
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
                openDetail()
            }
        }
    }

    private var header: some View {
        ZStack {
            Text("Messages").font(.title3.bold())
            HStack {
                circle("Friends", "person.2.fill", badge: model.incomingFriendRequestCount) {
                    model.openFriends()
                    openDetail()
                }
                Spacer()
                circle("New Message", "square.and.pencil") { model.presentQuickSwitcher() }
            }
        }
        .padding(.horizontal, 16)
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
        let isMuted = model.isChannelMuted(channel)
        let isPinned = model.pinnedDirectMessageIDs.contains(channel.id)
        return Button {
            model.recordForwardDestinationVisit(channel.id)
            model.channelSidebarSelection = channel.id
            openDetail()
        } label: {
            HStack(spacing: 12) {
                DirectMessageAvatar(
                    channel: channel, size: 46,
                    status: channel.kind == .directMessage ? member?.status ?? .offline : nil,
                    isMobile: member?.showsMobileIndicator ?? false,
                    animates: false
                )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(channel.name).fontWeight(channel.unreadCount > 0 && !isMuted ? .semibold : .regular)
                        if isMuted { Image(systemName: "bell.slash.fill").font(.caption).accessibilityLabel("Muted") }
                        if isPinned { Image(systemName: "pin.fill").font(.caption).accessibilityLabel("Pinned") }
                    }
                    Text(preview(channel, member: member)).font(.subheadline).foregroundStyle(.secondary)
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
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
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

    /// Only messages already loaded are previewed, so showing the list asks Discord for nothing.
    private func preview(_ channel: Channel, member: Member?) -> String {
        let isSuppressed = channel.kind == .directMessage
            && channel.recipients.first.map { model.userSuppressionReason($0.id) != nil } == true
        // The notification text already hides spoilers and names mentions and emoji.
        if !isSuppressed, let message = model.messageCache[channel.id]?.last,
           !message.content.isEmpty || !message.attachments.isEmpty
        {
            return NotificationContentPresentation.previewText(message: message, mentionLabel: nil)
        }
        if channel.kind == .groupDirectMessage { return "\(channel.recipients.count + 1) members" }
        return DirectMessageInboxPolicy.secondaryText(for: channel, member: member) ?? ""
    }

    private func age(_ date: Date) -> String {
        Duration.seconds(max(0, Date.now.timeIntervalSince(date)))
            .formatted(.units(allowed: [.weeks, .days, .hours, .minutes], width: .narrow, maximumUnitCount: 1))
    }
}
