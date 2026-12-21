import Foundation
import SakuraCordLiveActivityKit
import Testing

struct ActivityPriorityResolverTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func settings(order: [String] = [], enabled: [String] = ["a", "b", "c"]) -> LiveActivitySettings {
        var settings = LiveActivitySettings()
        settings.serverOrder = order
        for guildID in enabled {
            settings.servers[guildID] = ServerEventPrefs(enabled: true, leadTime: .sixHours)
        }
        return settings
    }

    func event(_ id: String, guild: String, inMinutes minutes: Double, active: Bool = false) -> EventCandidate {
        EventCandidate(id: id, guildID: guild, start: now.addingTimeInterval(minutes * 60), isActive: active)
    }

    func ids(_ activities: [PrioritizedActivity]) -> [String] {
        activities.map {
            switch $0.kind {
            case .incomingCall(let id), .ongoingCall(let id), .event(let id, _, _, _, _): id
            }
        }
    }

    func resolve(
        _ settings: LiveActivitySettings,
        ongoing: String? = "ongoing",
        incoming: String? = "incoming",
        events: [EventCandidate],
        serverListOrder: [String] = []
    ) -> [PrioritizedActivity] {
        ActivityPriorityResolver.resolve(
            settings: settings, ongoingCallID: ongoing, incomingCallID: incoming,
            events: events, serverListOrder: serverListOrder, now: now
        )
    }

    @Test func callsAlwaysOutrankEvents() {
        let result = resolve(settings(), events: [event("soon", guild: "a", inMinutes: 1)])
        #expect(ids(result) == ["incoming", "ongoing", "soon"])
        #expect(result.first?.relevanceScore == 1000)
    }

    @Test func eventsStartEarlyDuringACall() {
        var short = settings()
        short.servers["a"] = ServerEventPrefs(enabled: true, leadTime: .fiveMinutes)
        let far = [event("later", guild: "a", inMinutes: 50)]
        #expect(ids(resolve(short, ongoing: "ongoing", incoming: nil, events: far)) == ["ongoing", "later"])
        #expect(ids(resolve(short, ongoing: nil, incoming: nil, events: far)).isEmpty)
    }

    @Test func farEventsFollowServerPriority() {
        // Neither starts within the imminent window, so the higher server wins despite starting later.
        let result = resolve(
            settings(order: ["b", "a"]), ongoing: nil, incoming: nil,
            events: [event("a1", guild: "a", inMinutes: 50), event("b1", guild: "b", inMinutes: 100)]
        )
        #expect(ids(result) == ["b1", "a1"])
    }

    @Test func eventStartingSoonJumpsServerPriority() {
        let result = resolve(
            settings(order: ["a", "b"]), ongoing: nil, incoming: nil,
            events: [event("a1", guild: "a", inMinutes: 55), event("b1", guild: "b", inMinutes: 20)]
        )
        #expect(ids(result) == ["b1", "a1"])
    }

    @Test func overlappingEventsShareTheHigherServersActivity() {
        let result = resolve(
            settings(order: ["a", "b"]), ongoing: nil, incoming: nil,
            events: [event("b1", guild: "b", inMinutes: 40), event("a1", guild: "a", inMinutes: 50)]
        )
        #expect(ids(result) == ["a1"])
        guard case .event(_, _, _, _, let also) = result[0].kind else {
            Issue.record("not an event")
            return
        }
        #expect(also == ["b1"])
    }

    @Test func cappedKeepsCallsAndDropsLowestEvents() {
        let result = resolve(
            settings(),
            events: [
                event("wwdc", guild: "b", inMinutes: 100),
                event("roblox", guild: "a", inMinutes: 50),
                event("other", guild: "c", inMinutes: 200),
            ],
            serverListOrder: ["a", "b", "c"]
        )
        #expect(ids(ActivityPriorityResolver.capped(result)) == ["incoming", "ongoing", "roblox"])
        #expect(ids(ActivityPriorityResolver.capped(result, limit: 1)) == ["incoming", "ongoing"])
    }

    @Test func sameGuildTieBreaksByEarlierStart() {
        let result = resolve(
            settings(), ongoing: nil, incoming: nil,
            events: [event("later", guild: "a", inMinutes: 100), event("earlier", guild: "a", inMinutes: 50)]
        )
        #expect(ids(result) == ["earlier", "later"])
    }

    @Test func unorderedGuildsRankBelowOrderedInServerListOrder() {
        let result = resolve(
            settings(order: ["c"]), ongoing: nil, incoming: nil,
            events: [
                event("b1", guild: "b", inMinutes: 100),
                event("a1", guild: "a", inMinutes: 130),
                event("c1", guild: "c", inMinutes: 160),
            ],
            serverListOrder: ["a", "b", "c"]
        )
        #expect(ids(result) == ["c1", "a1", "b1"])
    }

    @Test func disabledServerOrMasterSwitchShowsNoEvents() {
        let events = [event("e", guild: "a", inMinutes: 10)]
        var serverOff = settings()
        serverOff.servers["a"] = ServerEventPrefs(enabled: false)
        #expect(resolve(serverOff, ongoing: nil, incoming: nil, events: events).isEmpty)
        var off = settings()
        off.scheduledEventsEnabled = false
        #expect(resolve(off, ongoing: nil, incoming: nil, events: events).isEmpty)
    }

    @Test(arguments: [
        (-60.0, EventStatus.upcoming), // exactly at showAt
        (-60.0 - 1 / 60, nil), // one second before showAt
        (-1 / 60, .upcoming), // one second before start
        (0, .startingNow), // at start, leaves the lead window
        (4.99, .startingNow),
        (60, .startingNow), // not yet started by the host
    ] as [(Double, EventStatus?)])
    func leadTimeWindow(minutesFromStart: Double, expected: EventStatus?) {
        let start = now
        let candidate = EventCandidate(id: "e", guildID: "a", start: start, isActive: false)
        let at = start.addingTimeInterval(minutesFromStart * 60)
        #expect(ActivityPriorityResolver.status(of: candidate, leadTime: .oneHour, now: at) == expected)
    }
}
