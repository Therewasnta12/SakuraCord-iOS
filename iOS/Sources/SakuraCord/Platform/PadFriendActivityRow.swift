import SakuraCordModels
import SwiftUI

/// Friends' current activities as a scrolling row of glass cards above the conversations.
struct PadFriendActivityRow: View {
    let model: AppModel

    var body: some View {
        let rows = model.friends.activeFriendRows
        if !rows.isEmpty {
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 16) {
                        ForEach(rows) { row in
                            Button { model.openDirectMessage(with: row.user) } label: { PadFriendActivityCard(row: row) }
                                .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                }
            }
            // A card resting half off the leading edge looks cut; the gap matches the margin so none peeks in.
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .selectionDisabled()
        }
    }
}

private struct PadFriendActivityCard: View {
    let row: FriendRow

    private var presence: UserPresence { row.presence }
    private var activity: ProfileActivity? { presence.activities.first }
    /// Custom-status-only friends get the compact avatar card; activities get the wide art card.
    private var activitySymbol: String? {
        if presence.isListeningToMusic { return "music.note" }
        return presence.activityText == nil ? nil : "gamecontroller.fill"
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
                ZStack {
                    Image(systemName: activitySymbol)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                    if let url = activity?.imageURL {
                        StaticRemoteImage(url: url, maximumPixelDimension: 192, contentMode: .fill, retriesFailedLoads: true)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 16))
                .glassEffect(.regular.tint(SakuraCordAccentColor.color.opacity(0.35)), in: .rect(cornerRadius: 16))
            } else {
                avatar(size: 52)
            }
            VStack(alignment: .leading, spacing: 2) {
                if activitySymbol != nil { avatar(size: 24) }
                Text(row.name).font(.headline).foregroundStyle(.primary)
                if let line {
                    Text(line).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: 140, alignment: .leading)
        }
        .padding(10)
        .frame(height: 84)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }

    private func avatar(size: CGFloat) -> some View {
        AvatarPresenceView(status: presence.status, avatarSize: size, indicatorSize: size * 0.3, isMobile: presence.showsMobileIndicator) {
            AvatarView(name: row.name, url: row.user.avatarURL, size: size, animates: false)
        }
    }
}
