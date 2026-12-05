import ActivityKit
import SakuraCordLiveActivityKit
import SwiftUI
import WidgetKit

struct ScheduledEventActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScheduledEventAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    GuildIcon(attributes: context.attributes, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.guildName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Text(context.attributes.eventName).font(.headline).lineLimit(2)
                    }
                    Spacer()
                    EventCountdown(context: context).font(.title.weight(.semibold))
                }
                EventDetails(attributes: context.attributes, others: context.state.others)
            }
            .padding()
            .sakuraActivityStyle()
            .widgetURL(context.attributes.deepLink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    GuildIcon(attributes: context.attributes, size: 40)
                }
                DynamicIslandExpandedRegion(.center) {
                    HStack(spacing: 8) {
                        Text(context.attributes.eventName).font(.headline).lineLimit(2)
                        EventCountdown(context: context, isCompact: true).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    EventDetails(attributes: context.attributes, others: context.state.others)
                }
            } compactLeading: {
                GuildIcon(attributes: context.attributes, size: 22)
            } compactTrailing: {
                EventCountdown(context: context, isCompact: true)
                    .font(.caption.weight(.semibold))
                    .minimumScaleFactor(0.7)
                    .frame(width: 44)
            } minimal: {
                GuildIcon(attributes: context.attributes, size: 22)
            }
            .widgetURL(context.attributes.deepLink)
            .keylineTint(.sakura)
        }
    }
}

/// What the event is, which server it is from and when it starts, then any event that starts alongside it.
private struct EventDetails: View {
    var attributes: ScheduledEventAttributes
    var others: [EventSummary]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("\(attributes.eventName) · \(attributes.guildName)").lineLimit(2)
            } icon: {
                Image(systemName: "calendar")
            }
            Label {
                Text(startText(attributes.startDate))
            } icon: {
                Image(systemName: "clock")
            }
            ForEach(others, id: \.self) { other in
                Label {
                    Text("\(other.name) · \(other.guildName) · \(startText(other.start))").lineLimit(2)
                } icon: {
                    Image(systemName: "calendar.badge.plus")
                }
                .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func startText(_ date: Date) -> String {
        let time = date.formatted(.dateTime.hour().minute())
        return Calendar.current.isDateInToday(date) ? time : date.formatted(.dateTime.weekday(.abbreviated)) + " " + time
    }
}

private struct GuildIcon: View {
    var attributes: ScheduledEventAttributes
    var size: CGFloat

    var body: some View {
        ActivityImage(file: attributes.guildIconFile, name: attributes.guildName, size: size)
    }
}

/// The countdown, or once the start has passed, the final call to join; the stale frame is that final state.
private struct EventCountdown: View {
    var context: ActivityViewContext<ScheduledEventAttributes>
    var isCompact = false

    var body: some View {
        let start = context.attributes.startDate
        // A start in the past would make a reversed range, which traps.
        if context.state.status == .upcoming, !context.isStale, start > .now {
            Text(start, style: .timer)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        } else if isCompact {
            Text(context.state.status == .live ? "Live" : "Now").foregroundStyle(Color.sakura)
        } else {
            Text(context.state.status == .live ? "Live now · tap to join" : "Starting now · tap to join")
                .foregroundStyle(Color.sakura)
        }
    }
}
