import Foundation

public enum EventStatus: String, Codable, Hashable, Sendable {
    case upcoming, startingNow, live
}

/// A scheduled event as Discord reports it, before any window or setting is applied.
public struct EventCandidate: Equatable, Sendable {
    public var id: String
    public var guildID: String
    public var start: Date
    /// Discord's own `status` is reduced to this: active events are live, scheduled ones are not.
    public var isActive: Bool

    public init(id: String, guildID: String, start: Date, isActive: Bool) {
        self.id = id
        self.guildID = guildID
        self.start = start
        self.isActive = isActive
    }
}

public struct PrioritizedActivity: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case incomingCall(id: String)
        case ongoingCall(id: String)
        case event(id: String, guildID: String, start: Date, status: EventStatus, alsoIDs: [String])
    }

    public var kind: Kind
    public var relevanceScore: Double

    public var isCall: Bool {
        if case .event = kind { false } else { true }
    }
}

/// Ranks the activities that should be alive right now. Pure, so it can be tested without ActivityKit.
public enum ActivityPriorityResolver {
    /// iOS shows one activity in the Dynamic Island at a time; more than this crowds the lock screen.
    public static let activityCap = 3
    /// A starting event keeps showing "Starting now" this long after its start time.
    public static let startingGrace: TimeInterval = 5 * 60

    /// An event this close to starting jumps ahead of the server order.
    public static let imminentWindow: TimeInterval = 30 * 60
    /// Events starting this close together share one activity; the higher-priority server leads.
    public static let overlapWindow: TimeInterval = 15 * 60

    /// Calls first. Then events starting soon, soonest first; then the rest by server priority.
    /// Events that start together are folded into the lead's activity (`alsoIDs`) instead of taking slots.
    public static func resolve(
        settings: LiveActivitySettings,
        ongoingCallID: String?,
        incomingCallID: String?,
        events: [EventCandidate],
        serverListOrder: [String],
        now: Date
    ) -> [PrioritizedActivity] {
        var result: [PrioritizedActivity] = []
        if settings.incomingCallEnabled, let incomingCallID {
            result.append(PrioritizedActivity(kind: .incomingCall(id: incomingCallID), relevanceScore: 1000))
        }
        if settings.ongoingCallEnabled, let ongoingCallID {
            result.append(PrioritizedActivity(kind: .ongoingCall(id: ongoingCallID), relevanceScore: 900))
        }
        guard settings.scheduledEventsEnabled else { return result }

        let rank = serverRank(settings: settings, serverListOrder: serverListOrder)
        // A live event began in the past, but it is happening now.
        func when(_ event: EventCandidate) -> Date { event.isActive ? now : event.start }
        let shown = events.compactMap { event -> (event: EventCandidate, status: EventStatus)? in
            let prefs = settings.prefs(for: event.guildID)
            // ActivityKit only starts an activity in the foreground, and a call keeps the app in the background,
            // so an event is started early enough to already be running when it is due.
            let inCall = ongoingCallID != nil || incomingCallID != nil
            let lead = inCall && prefs.leadTime.rawValue < LeadTime.oneHour.rawValue ? LeadTime.oneHour : prefs.leadTime
            guard prefs.enabled, let status = status(of: event, leadTime: lead, now: now) else { return nil }
            return (event, status)
        }.sorted { when($0.event) != when($1.event) ? when($0.event) < when($1.event) : rank($0.event.guildID) < rank($1.event.guildID) }

        var clusters: [[(event: EventCandidate, status: EventStatus)]] = []
        for item in shown {
            if let anchor = clusters.last?.first, when(item.event).timeIntervalSince(when(anchor.event)) <= overlapWindow {
                clusters[clusters.count - 1].append(item)
            } else {
                clusters.append([item])
            }
        }
        let ordered = clusters.map { $0.sorted { rank($0.event.guildID) < rank($1.event.guildID) } }
        func isImminent(_ cluster: [(event: EventCandidate, status: EventStatus)]) -> Bool {
            cluster.contains { when($0.event).timeIntervalSince(now) <= imminentWindow }
        }
        // `ordered` keeps the clusters in start order, so the soon ones are already soonest first.
        let ranked = ordered.filter(isImminent)
            + ordered.filter { !isImminent($0) }.sorted { rank($0[0].event.guildID) < rank($1[0].event.guildID) }
        for (index, cluster) in ranked.enumerated() {
            let lead = cluster[0]
            let kind = PrioritizedActivity.Kind.event(
                id: lead.event.id, guildID: lead.event.guildID, start: lead.event.start, status: lead.status,
                alsoIDs: cluster.dropFirst().map(\.event.id)
            )
            result.append(PrioritizedActivity(kind: kind, relevanceScore: 800 - Double(index)))
        }
        return result
    }

    /// Keeps every call, then the highest-scoring events until the cap is reached.
    public static func capped(_ activities: [PrioritizedActivity], limit: Int = activityCap) -> [PrioritizedActivity] {
        let calls = activities.filter(\.isCall)
        let events = activities.filter { !$0.isCall }.prefix(max(0, limit - calls.count))
        return (calls + events).sorted { $0.relevanceScore > $1.relevanceScore }
    }

    /// An event shows from its lead time until a few minutes after it starts, or for as long as it is live.
    public static func status(of event: EventCandidate, leadTime: LeadTime, now: Date) -> EventStatus? {
        if event.isActive { return .live }
        if leadTime.isInWindow(start: event.start, now: now) { return .upcoming }
        if now >= event.start, now < event.start.addingTimeInterval(startingGrace) { return .startingNow }
        return nil
    }

    /// Position of a guild: its place in `serverOrder`, then servers missing from it in server-list order below those.
    private static func serverRank(settings: LiveActivitySettings, serverListOrder: [String]) -> (String) -> Int {
        let order = settings.serverOrder + serverListOrder
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return { rank[$0] ?? order.count }
    }
}
