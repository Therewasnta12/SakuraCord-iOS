import ActivityKit
import AppIntents
import SakuraCordLiveActivityKit
import SwiftUI
import WidgetKit

struct ScheduledEventActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScheduledEventAttributes.self) { context in
            let page = EventPage(context)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    GuildIcon(attributes: context.attributes, page: page, size: 44)
                    EventTitle(page: page)
                    Spacer(minLength: 8)
                    EventCountdown(page: page, isStale: context.isStale).font(.title2.weight(.semibold)).foregroundStyle(Color.sakura)
                }
                EventTime(page: page)
                PageControls(context: context)
            }
            .padding()
            .sakuraActivityStyle()
            .widgetURL(page.deepLink)
        } dynamicIsland: { context in
            let page = EventPage(context)
            let lead = EventPage(context, page: 0)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    GuildIcon(attributes: context.attributes, page: page, size: 36).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    EventCountdown(page: page, isStale: context.isStale, isCompact: true)
                        .font(.title3.weight(.semibold)).foregroundStyle(Color.sakura)
                        .minimumScaleFactor(0.7)
                        // Wide enough for h:mm:ss, which 72pt clipped to "1:1…".
                        .frame(maxWidth: 110, alignment: .trailing)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    EventTitle(page: page)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        EventTime(page: page)
                        PageControls(context: context)
                    }
                    .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
                }
            } compactLeading: {
                GuildIcon(attributes: context.attributes, page: lead, size: 22)
            } compactTrailing: {
                EventCountdown(page: lead, isStale: context.isStale, isCompact: true, count: context.state.others.count + 1)
                    .font(.caption.weight(.semibold))
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 56, alignment: .leading)
            } minimal: {
                GuildIcon(attributes: context.attributes, page: lead, size: 22)
            }
            .widgetURL(page.deepLink)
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

    init(_ context: ActivityViewContext<ScheduledEventAttributes>, page: Int? = nil) {
        let state = context.state
        index = min(max(page ?? state.page, 0), state.others.count)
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

/// When the event starts and ends; once it has started, only the end is still news.
private struct EventTime: View {
    var page: EventPage

    var body: some View {
        Group {
            if page.status == .upcoming {
                Label(page.end.map { "\(timeText(page.start)) – \(timeText($0))" } ?? timeText(page.start), systemImage: "clock")
            } else if let end = page.end {
                Label("Ends \(timeText(end))", systemImage: "clock")
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func timeText(_ date: Date) -> String {
        let time = date.formatted(.dateTime.hour().minute())
        return Calendar.current.isDateInToday(date) ? time : date.formatted(.dateTime.weekday(.abbreviated)) + " " + time
    }
}

/// Previous and next buttons with the position, shown only when more than one event shares the activity.
private struct PageControls: View {
    var context: ActivityViewContext<ScheduledEventAttributes>

    var body: some View {
        let count = context.state.others.count + 1
        if count > 1 {
            let id = context.attributes.eventID
            HStack {
                Button(intent: TurnEventPageIntent(eventID: id, offset: -1)) { glyph("chevron.left") }
                Spacer()
                Text("\(EventPage(context).index + 1) of \(count) events")
                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button(intent: TurnEventPageIntent(eventID: id, offset: 1)) { glyph("chevron.right") }
            }
            .buttonStyle(.plain)
        }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.caption.weight(.bold))
            .frame(width: 32, height: 28)
            .glassEffect(.regular.interactive(), in: .capsule)
    }
}

private struct GuildIcon: View {
    var attributes: ScheduledEventAttributes
    var page: EventPage
    var size: CGFloat

    var body: some View {
        // Only the lead's icon fits in the 4 KB the activity may carry.
        if page.index == 0, let data = attributes.guildIcon, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
        } else {
            InitialsCircle(name: page.guildName, size: size)
        }
    }
}

/// The countdown, or once the start has passed, the final call to join; the stale frame is that final state.
private struct EventCountdown: View {
    var page: EventPage
    var isStale: Bool
    var isCompact = false
    var count = 1

    var body: some View {
        // A start in the past would make a reversed range, which traps.
        if page.status == .upcoming, !isStale, page.start > .now {
            Text(page.start, style: .timer)
                .monospacedDigit()
                .lineLimit(1)
                .multilineTextAlignment(.leading)
        } else if page.status == .live, isStale {
            Text("Ended").foregroundStyle(.secondary)
        } else if isCompact {
            Text((page.status == .live ? "Live" : "Now") + (count > 1 ? " \(count)" : "")).foregroundStyle(Color.sakura)
        } else {
            Text(page.status == .live ? "Live now · tap to join" : "Starting now · tap to join")
                .foregroundStyle(Color.sakura)
        }
    }
}
