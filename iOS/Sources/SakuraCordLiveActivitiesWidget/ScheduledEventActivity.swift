import ActivityKit
import SakuraCordLiveActivityKit
import SwiftUI
import WidgetKit

struct ScheduledEventActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScheduledEventAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    GuildIcon(attributes: context.attributes, size: 44)
                    EventTitle(attributes: context.attributes)
                    Spacer(minLength: 8)
                    EventCountdown(context: context).font(.title2.weight(.semibold)).foregroundStyle(Color.sakura)
                }
                EventDetails(attributes: context.attributes, state: context.state)
            }
            .padding()
            .sakuraActivityStyle()
            .widgetURL(context.attributes.deepLink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    GuildIcon(attributes: context.attributes, size: 36).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    EventCountdown(context: context, isCompact: true)
                        .font(.title3.weight(.semibold)).foregroundStyle(Color.sakura)
                        .minimumScaleFactor(0.7)
                        // Wide enough for h:mm:ss, which 72pt clipped to "1:1…".
                        .frame(maxWidth: 110, alignment: .trailing)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    EventTitle(attributes: context.attributes)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    EventDetails(attributes: context.attributes, state: context.state)
                        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
                }
            } compactLeading: {
                GuildIcon(attributes: context.attributes, size: 22)
            } compactTrailing: {
                EventCountdown(context: context, isCompact: true)
                    .font(.caption.weight(.semibold))
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 56, alignment: .leading)
            } minimal: {
                GuildIcon(attributes: context.attributes, size: 22)
            }
            .widgetURL(context.attributes.deepLink)
            .keylineTint(.sakura)
        }
    }
}

private struct EventTitle: View {
    var attributes: ScheduledEventAttributes

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(attributes.eventName).font(.headline).lineLimit(1)
            Text(attributes.guildName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// When the event starts and ends, then any event that starts alongside it.
private struct EventDetails: View {
    var attributes: ScheduledEventAttributes
    var state: ScheduledEventAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Once the start has passed, the header already says so; only the end is still news.
            if state.status == .upcoming {
                Label(state.endDate.map { "\(startText(attributes.startDate)) – \(startText($0))" } ?? startText(attributes.startDate),
                      systemImage: "clock")
            } else if let end = state.endDate {
                Label("Ends \(startText(end))", systemImage: "clock")
            }
            ForEach(state.others, id: \.self) { other in
                Label("\(other.name) · \(startText(other.start))", systemImage: "calendar.badge.plus")
                    .lineLimit(1)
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
        if let data = attributes.guildIcon, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
        } else {
            InitialsCircle(name: attributes.guildName, size: size)
        }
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
                .multilineTextAlignment(.leading)
        } else if context.state.status == .live, context.isStale {
            Text("Ended").foregroundStyle(.secondary)
        } else if isCompact {
            let count = context.state.others.isEmpty ? "" : " \(context.state.others.count + 1)"
            Text((context.state.status == .live ? "Live" : "Now") + count).foregroundStyle(Color.sakura)
        } else {
            Text(context.state.status == .live ? "Live now · tap to join" : "Starting now · tap to join")
                .foregroundStyle(Color.sakura)
        }
    }
}
