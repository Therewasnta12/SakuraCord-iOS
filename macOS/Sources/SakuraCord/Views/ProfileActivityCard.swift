import SakuraCordModels
import SwiftUI

/// Discord's profile activity card: what someone is playing, streaming, listening to,
/// watching or competing in, with its image and a time bar or elapsed time.
struct ProfileActivityCard: View {
    let activity: ProfileActivity

    var body: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(8)) {
            Text(activity.heading)
                .font(.interface(.caption).weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: InterfaceScale.metric(10)) {
                // AsyncImage never retries a failed download and keeps nothing, so art that missed once stayed blank.
                ZStack {
                    Image(systemName: activity.type == 2 ? "music.note" : "gamecontroller")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.quaternary)
                    if let url = activity.imageURL {
                        StaticRemoteImage(url: url, maximumPixelDimension: 256, contentMode: .fill, retriesFailedLoads: true)
                    }
                }
                .frame(width: InterfaceScale.metric(60), height: InterfaceScale.metric(60))
                .clipShape(.rect(cornerRadius: InterfaceScale.metric(8)))
                VStack(alignment: .leading, spacing: InterfaceScale.metric(2)) {
                    // A song's title is its details; a game's own name leads.
                    Text(activity.type == 2 ? activity.details ?? activity.name : activity.name)
                        .font(.interface(.subheadline).weight(.semibold)).foregroundStyle(.primary)
                    if activity.type == 2 {
                        if let artist = activity.state { Text("by \(artist)") }
                        if let album = activity.imageText { Text("on \(album)") }
                    } else {
                        if let details = activity.details { Text(details) }
                        if let state = activity.state { Text(state) }
                    }
                    if activity.end == nil, let start = activity.start {
                        Text(start, style: .timer).monospacedDigit() + Text(" elapsed")
                    }
                }
                .lineLimit(1)
                .font(.interface(.caption))
                .foregroundStyle(.secondary)
            }
            if let start = activity.start, let end = activity.end, end > start {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let total = end.timeIntervalSince(start)
                    let elapsed = min(max(context.date.timeIntervalSince(start), 0), total)
                    VStack(spacing: InterfaceScale.metric(2)) {
                        ProgressView(value: elapsed, total: total).tint(.primary)
                        HStack {
                            Text(Duration.seconds(elapsed), format: .time(pattern: .minuteSecond))
                            Spacer()
                            Text(Duration.seconds(total), format: .time(pattern: .minuteSecond))
                        }
                        .font(.interface(.caption2).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(InterfaceScale.metric(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: InterfaceScale.metric(12)))
        .accessibilityElement(children: .combine)
    }
}
