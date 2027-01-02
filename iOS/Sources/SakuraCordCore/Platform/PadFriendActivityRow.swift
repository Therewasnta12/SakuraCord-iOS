import SakuraCordModels
import SwiftUI

/// Online friends and their current activities as a scrolling row of glass cards above the conversations.
struct PadFriendActivityRow: View {
    let model: AppModel
    var calls: [PadVoiceCard] = []
    @State private var position = ScrollPosition()
    @State private var isPastEnd = false
    @State private var isIdle = true

    var body: some View {
        let rows = model.friends.onlineFriendRows
        if !rows.isEmpty || !calls.isEmpty {
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 10) {
                    LazyHStack(spacing: 16) {
                        ForEach(calls) { call in
                            Button(action: call.open) { PadVoiceCardLabel(card: call) }
                                .buttonStyle(.plain)
                        }
                        ForEach(rows) { row in
                            Button { showProfile(row) } label: { PadFriendActivityCard(model: model, row: row) }
                                .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                }
            }
            // A card resting half off the leading edge looks cut; the gap matches the margin so none peeks in.
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            // A friend going offline can leave the offset past the shorter row's end, with blank space after it.
            .scrollPosition($position)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let insets = geometry.contentInsets
                let end = geometry.contentSize.width + insets.trailing - geometry.containerSize.width
                return geometry.contentOffset.x > max(-insets.leading, end) + 1
            } action: { _, pastEnd in
                isPastEnd = pastEnd
            }
            .onScrollPhaseChange { _, phase in isIdle = phase == .idle }
            .onChange(of: isPastEnd && isIdle) { _, stranded in
                if stranded { withAnimation { position.scrollTo(edge: .trailing) } }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .selectionDisabled()
        }
    }

    /// Friends are not in the member store here, so the profile takes its presence from the row.
    private func showProfile(_ row: FriendRow) {
        var member = Member(user: row.user, roleName: "", status: row.presence.status)
        member.customStatus = row.presence.customStatus
        member.isMobileOnly = row.presence.isMobileOnly
        member.activities = row.presence.activities
        PadLayout.forModel(model).profileRequestID = model.presentProfile(for: member, in: nil, destination: .contextual)
    }
}

private struct PadFriendActivityCard: View {
    let model: AppModel
    let row: FriendRow

    private var presence: UserPresence { row.presence }
    private var activity: ProfileActivity? { presence.activities.first }
    /// Activities get the wide art card, a custom status the compact avatar card, neither the avatar alone.
    private var activitySymbol: String? {
        // activityText falls back to the custom status, so it cannot tell a game from a status.
        guard let activity else { return nil }
        return activity.type == 2 ? "music.note" : "gamecontroller.fill"
    }

    /// A song reads as title and artist, a game as its name, as Discord's activity cards do.
    private var line: String? {
        guard let activity else { return presence.activityText ?? presence.customStatus }
        guard activity.type == 2 else { return activity.name }
        return [activity.details, activity.state?.replacingOccurrences(of: "; ", with: ", ")]
            .compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            if let activitySymbol {
                // Game logos can be transparent, so the symbol must not sit behind them.
                Group {
                    if let url = activity.flatMap(model.activityArtworkURL) {
                        StaticRemoteImage(url: url, maximumPixelDimension: 192, contentMode: .fill, retriesFailedLoads: true)
                    } else {
                        Image(systemName: activitySymbol)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 16))
                .glassEffect(.regular.tint(SakuraCordAccentColor.color.opacity(0.35)), in: .rect(cornerRadius: 16))
            } else {
                avatar(size: 52)
            }
            if let line {
                VStack(alignment: .leading, spacing: 2) {
                    if activitySymbol != nil { avatar(size: 24) }
                    Text(row.name).font(.headline).foregroundStyle(.primary)
                    Text(line).font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: 140, alignment: .leading)
            }
        }
        .padding(10)
        .frame(minHeight: 84)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
        .task(id: activity?.applicationID) { model.requestActivityArtwork(activity) }
    }

    private func avatar(size: CGFloat) -> some View {
        AvatarPresenceView(status: presence.status, avatarSize: size, indicatorSize: size * 0.3, isMobile: presence.showsMobileIndicator) {
            AvatarView(name: row.name, url: row.user.avatarURL, size: size, animates: false)
        }
    }
}

/// A voice channel or call with someone in it, shown ahead of the activities.
struct PadVoiceCard: Identifiable {
    let id: ChannelID
    let title: String
    let subtitle: String
    let avatarURL: URL?
    let open: () -> Void
}

private struct PadVoiceCardLabel: View {
    let card: PadVoiceCard

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: card.title, url: card.avatarURL, size: 52, animates: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title).font(.headline).foregroundStyle(.primary)
                Label(card.subtitle, systemImage: "speaker.wave.2.fill").font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: 160, alignment: .leading)
        }
        .padding(10)
        .frame(minHeight: 84)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }
}
