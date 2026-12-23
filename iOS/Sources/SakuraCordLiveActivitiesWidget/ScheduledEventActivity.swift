import ActivityKit
import AppIntents
import SakuraCordLiveActivityKit
import SwiftUI
import WidgetKit

struct ScheduledEventActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScheduledEventAttributes.self) { context in
            let lead = EventPage(context, 0)
            Group {
                if context.state.others.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            GuildIcon(context: context, page: lead, size: 44)
                            EventTitle(page: lead)
                            Spacer(minLength: 8)
                            EventCountdown(page: lead, isStale: context.isStale).font(.title2.weight(.semibold)).foregroundStyle(Color.sakura)
                        }
                        EventTime(page: lead)
                    }
                } else {
                    EventList(context: context)
                }
            }
            .padding()
            .sakuraActivityStyle()
            .widgetURL(lead.deepLink)
        } dynamicIsland: { context in
            let lead = EventPage(context, 0)
            let isList = !context.state.others.isEmpty
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if !isList { GuildIcon(context: context, page: lead, size: 36).padding(.leading, 6) }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !isList {
                        EventCountdown(page: lead, isStale: context.isStale, isCompact: true)
                            .font(.title3.weight(.semibold)).foregroundStyle(Color.sakura)
                            .minimumScaleFactor(0.7)
                            // Wide enough for h:mm:ss, which 72pt clipped to "1:1…".
                            .frame(maxWidth: 110, alignment: .trailing)
                            .padding(.trailing, 6)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    if !isList { EventTitle(page: lead) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Group {
                        if isList { EventList(context: context) } else { EventTime(page: lead) }
                    }
                    // The list needs the height for its wrapped lines; the system clips at 160 pt.
                    .padding(.horizontal, 8).padding(.top, isList ? 2 : 8).padding(.bottom, isList ? 0 : 4)
                }
            } compactLeading: {
                GuildIcon(context: context, page: lead, size: 22)
            } compactTrailing: {
                EventCountdown(page: lead, isStale: context.isStale, isCompact: true, count: context.state.others.count + 1)
                    .font(.caption.weight(.semibold))
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 56, alignment: .leading)
            } minimal: {
                GuildIcon(context: context, page: lead, size: 22)
            }
            .widgetURL(lead.deepLink)
            .keylineTint(.sakura)
        }
    }
}

/// One event of the activity: the lead from its attributes, or one that starts alongside it.
private struct EventPage {
    var index: Int
    var name: String
    var guildName: String
    var start: Date
    var end: Date?
    var status: EventStatus
    var deepLink: URL

    init(_ context: ActivityViewContext<ScheduledEventAttributes>, _ index: Int) {
        let state = context.state
        self.index = index
        if index == 0 {
            let lead = context.attributes
            (name, guildName, start, end, status, deepLink) = (
                lead.eventName, lead.guildName, lead.startDate, state.endDate, state.status, lead.deepLink
            )
        } else {
            let other = state.others[index - 1]
            (name, guildName, start, end, status, deepLink) = (
                other.name, other.guildName, other.start, other.end, other.status, other.deepLink
            )
        }
    }
}

private struct EventTitle: View {
    var page: EventPage

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(page.name).font(.headline).lineLimit(1)
            Text(page.guildName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// When the event starts, or started, and when it ends.
private struct EventTime: View {
    var page: EventPage

    var body: some View {
        Label(page.times, systemImage: "clock")
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension EventPage {
    /// Discord events need not have an end time.
    var times: String {
        // An event started early is live before its scheduled start.
        let begins = (status == .upcoming || start > .now ? "Starts " : "Started ") + timeText(start)
        return end.map { "\(begins) · Ends \(timeText($0))" } ?? begins
    }

    private func timeText(_ date: Date) -> String {
        let time = date.formatted(.dateTime.hour().minute())
        return Calendar.current.isDateInToday(date) ? time : date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

/// Every event sharing the activity, each row opening its server's events.
private struct EventList: View {
    var context: ActivityViewContext<ScheduledEventAttributes>

    var body: some View {
        let count = context.state.others.count + 1
        // The system clips an activity at 160 pt: three rows fit, or two and the overflow line.
        let shown = count > 3 ? 2 : count
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<shown, id: \.self) { index in
                let page = EventPage(context, index)
                Link(destination: page.deepLink) {
                    HStack(spacing: 10) {
                        GuildIcon(context: context, page: page, size: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(page.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                .minimumScaleFactor(0.8)
                            // Two rows have the height to give the times their own line; three do not.
                            Text("\(page.guildName)\(count > 2 ? " · " : "\n")\(page.times)")
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(count > 2 ? 1 : 2)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 8)
                        // The activity goes stale with the lead; the others end on their own clock.
                        EventCountdown(
                            page: page, isStale: index == 0 ? context.isStale : page.end.map { $0 < .now } == true,
                            isCompact: true, alignment: .trailing
                        )
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.sakura)
                        // Only the timer is greedy; capping a word too would reserve width the title needs.
                        .lineLimit(1)
                        .frame(maxWidth: page.status == .upcoming && page.start > .now ? 80 : nil, alignment: .trailing)
                    }
                }
            }
            if count > shown {
                Text("+\(count - shown) more events").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }
}

private struct GuildIcon: View {
    var context: ActivityViewContext<ScheduledEventAttributes>
    var page: EventPage
    var size: CGFloat

    var body: some View {
        // Only the lead's icon fits in the 4 KB the activity may carry.
        if page.index == 0, let data = context.state.guildIcon, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
        } else {
            InitialsCircle(name: page.guildName, size: size)
        }
    }
}

/// The countdown, or once the start has passed, the final call to look; the stale frame is that final state.
private struct EventCountdown: View {
    var page: EventPage
    var isStale: Bool
    var isCompact = false
    var count = 1
    var alignment = TextAlignment.leading

    var body: some View {
        // A start in the past would make a reversed range, which traps.
        if page.status == .upcoming, !isStale, page.start > .now {
            Text(page.start, style: .timer)
                .monospacedDigit()
                .lineLimit(1)
                .multilineTextAlignment(alignment)
        } else if page.status == .live, isStale {
            Text("Ended").foregroundStyle(.secondary)
        } else if isCompact {
            Text((page.status == .live ? "Live" : "Now") + (count > 1 ? " \(count)" : "")).foregroundStyle(Color.sakura)
        } else {
            Text(page.status == .live ? "Live now · tap to view" : "Starting now · tap to view")
                .foregroundStyle(Color.sakura)
        }
    }
}
