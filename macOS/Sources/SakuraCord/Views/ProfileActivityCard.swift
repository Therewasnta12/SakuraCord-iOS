import SakuraCordModels
import SwiftUI

/// Discord's profile activity card: what someone is playing, streaming, listening to,
/// watching or competing in, with its image and a time bar or elapsed time. Tapping
/// opens the song. Layout ported from DinanathDash/SakuraCord feat/rich-presence-rpc (GPL-3.0).
struct ProfileActivityCard: View {
    let activity: ProfileActivity
    @Environment(\.openURL) private var openURL
    @Environment(\.serverTagCardModel) private var model

    private var isMusic: Bool { activity.type == 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(8)) {
            Text(activity.heading)
                .font(.interface(.caption).weight(.bold))
                .foregroundStyle(.secondary)
            HStack(spacing: InterfaceScale.metric(12)) {
                // AsyncImage never retries a failed download and keeps nothing, so art that missed once stayed blank.
                // Game logos can be transparent, so the symbol must not sit behind them.
                Group {
                    if let url = model?.activityArtworkURL(activity) ?? activity.imageURL {
                        StaticRemoteImage(url: url, maximumPixelDimension: 256, contentMode: .fill, retriesFailedLoads: true)
                    } else {
                        Image(systemName: isMusic ? "music.note" : "gamecontroller")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: InterfaceScale.metric(64), height: InterfaceScale.metric(64))
                .background(.quaternary)
                .clipShape(.rect(cornerRadius: InterfaceScale.metric(10)))
                details
            }
        }
        .padding(InterfaceScale.metric(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: InterfaceScale.metric(18)))
        .overlay {
            RoundedRectangle(cornerRadius: InterfaceScale.metric(18)).stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .contentShape(.rect(cornerRadius: InterfaceScale.metric(18)))
        .task(id: activity.applicationID) { model?.requestActivityArtwork(activity) }
        .onTapGesture { if let url = activity.url { openURL(url) } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(activity.url == nil ? [] : .isLink)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(3)) {
            // A song's title is its details; a game's own name leads.
            Text(isMusic ? activity.details ?? activity.name : activity.name)
                .font(.interface(.subheadline).weight(.semibold)).foregroundStyle(.primary)
            if isMusic {
                // Spotify separates several artists with semicolons.
                if let artist = activity.state { Text("by \(artist.replacingOccurrences(of: "; ", with: ", "))") }
                if let album = activity.imageText { Text("on \(album)") }
            } else {
                if let details = activity.details { Text(details) }
                if let state = activity.state { Text(state) }
            }
            if let start = activity.start, let end = activity.end, end > start {
                progress(start: start, end: end)
            } else if let start = activity.start {
                Text(start, style: .timer).monospacedDigit() + Text(" elapsed")
            }
        }
        .lineLimit(1)
        .font(.interface(.caption))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func progress(start: Date, end: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let total = end.timeIntervalSince(start)
            let elapsed = min(max(context.date.timeIntervalSince(start), 0), total)
            VStack(spacing: InterfaceScale.metric(3)) {
                Capsule().fill(.quaternary)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(.primary).frame(width: proxy.size.width * elapsed / total)
                        }
                    }
                    .frame(height: InterfaceScale.metric(4))
                HStack {
                    Text(Duration.seconds(elapsed), format: .time(pattern: .minuteSecond))
                    Spacer()
                    Text(Duration.seconds(total), format: .time(pattern: .minuteSecond))
                }
                .font(.interface(.caption2).monospacedDigit())
            }
            .padding(.top, InterfaceScale.metric(3))
        }
    }
}
