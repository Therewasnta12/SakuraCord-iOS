import SakuraCordModels
import SwiftUI

/// Discord's "Listening to Spotify" profile card: cover, track, artist, album and a time bar.
struct ListeningActivityCard: View {
    let activity: ListeningActivity

    var body: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(8)) {
            Text("Listening to \(activity.service)")
                .font(.interface(.caption).weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: InterfaceScale.metric(10)) {
                AsyncImage(url: activity.artworkURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "music.note").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.quaternary)
                }
                .frame(width: InterfaceScale.metric(60), height: InterfaceScale.metric(60))
                .clipShape(.rect(cornerRadius: InterfaceScale.metric(8)))
                VStack(alignment: .leading, spacing: InterfaceScale.metric(2)) {
                    Text(activity.title).font(.interface(.subheadline).weight(.semibold)).lineLimit(1)
                    if let artist = activity.artist { Text("by \(artist)").lineLimit(1) }
                    if let album = activity.album { Text("on \(album)").lineLimit(1) }
                }
                .font(.interface(.caption))
                .foregroundStyle(.secondary)
            }
            if let start = activity.start, let end = activity.end, end > start {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = min(max(context.date.timeIntervalSince(start), 0), end.timeIntervalSince(start))
                    VStack(spacing: InterfaceScale.metric(2)) {
                        ProgressView(value: elapsed, total: end.timeIntervalSince(start))
                            .tint(.primary)
                        HStack {
                            Text(Duration.seconds(elapsed), format: .time(pattern: .minuteSecond))
                            Spacer()
                            Text(Duration.seconds(end.timeIntervalSince(start)), format: .time(pattern: .minuteSecond))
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
