@testable import SakuraCordCore
import ActivityKit
import AVFoundation
import Foundation
import MediaPipeline
import Observation
import os
import SakuraCordLiveActivityKit
import SakuraCordModels
import UIKit

/// Keeps the app's Live Activities matching its calls and the scheduled events the user follows.
@Observable
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    /// Whether the user allows Live Activities for the app in Settings.
    private(set) var areActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled

    /// Why the last activity could not start, shown in Settings since a sideloaded build has no logs to read.
    private(set) var lastStartError: String?

    @ObservationIgnored private weak var model: AppModel?
    /// The router holds the controller weakly.
    @ObservationIgnored private var callController: AppModelCallController?
    @ObservationIgnored private var didBecomeActiveToken: NotificationCenter.ObservationToken?
    @ObservationIgnored private let eventService = ScheduledEventService()
    @ObservationIgnored private var reconcileTask: Task<Void, Never>?
    @ObservationIgnored private var needsReconcile = false
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private var ringStarts: [String: Date] = [:]
    @ObservationIgnored private var lastUpdates: [String: Date] = [:]
    @ObservationIgnored private var failedAssets: [String: Date] = [:]
    /// Downloaded once per image; a call updates several times a second.
    @ObservationIgnored private var inlineAvatars: [URL: Data] = [:]
    /// "Type/key" of each activity that was running after the last pass.
    @ObservationIgnored private var live: Set<String> = []
    /// Whether the call's activity lists its participants; the island has no other way to hold a menu.
    @ObservationIgnored private var showsParticipants = false
    /// Activities the user swiped away; not requested again until they stop being wanted.
    @ObservationIgnored private var dismissed: Set<String> = []

    private static let logger = Logger(subsystem: "dev.sakuracord.SakuraCordPad", category: "LiveActivities")
    private static let ringTimeout: TimeInterval = 30
    /// A call's activity is refreshed well inside this; one that outlives it belongs to an app that was killed mid-call.
    private static let callStaleAfter: TimeInterval = 90
    private static let updateInterval: TimeInterval = 0.25

    private init() {}

    func start(model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        let controller = AppModelCallController(model: model)
        callController = controller
        CallKitManager.shared.controller = controller
        LiveActivityIntentRouter.controller = controller
        didBecomeActiveToken = NotificationCenter.default.addObserver(of: UIApplication.self, for: .didBecomeActive) { _ in
            let manager = LiveActivityManager.shared
            // A network or permission change may have happened while away.
            manager.failedAssets = [:]
            manager.eventService.invalidate()
            // Not urgent, and the system is still collapsing the island that brought the user back.
            Task {
                try? await Task.sleep(for: .seconds(1))
                manager.reconcile()
            }
        }
        // A quit app takes its calls with it, but the island would otherwise keep showing them.
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            let ended = DispatchSemaphore(value: 0)
            Task.detached {
                for activity in Activity<OngoingCallAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
                for activity in Activity<IncomingCallAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
                ended.signal()
            }
            _ = ended.wait(timeout: .now() + 1)
        }
        Task {
            var last: Snapshot?
            for await snapshot in Observations({ @MainActor in Snapshot(model) }) where snapshot != last {
                last = snapshot
                reconcile()
            }
        }
        Task {
            for await enabled in ActivityAuthorizationInfo().activityEnablementUpdates {
                areActivitiesEnabled = enabled
                reconcile()
            }
        }
    }

    func toggleParticipants() {
        showsParticipants.toggle()
        reconcileForTap()
    }

    /// A tap on the island is answered at once; the throttle is for the stream of speaking changes.
    func reconcileForTap() {
        lastUpdates = [:]
        reconcile()
    }

    /// Coalesces requests into one pass at a time; a request during a pass runs another after it.
    func reconcile() {
        needsReconcile = true
        guard reconcileTask == nil else { return }
        reconcileTask = Task {
            while needsReconcile, let model {
                needsReconcile = false
                await apply(Snapshot(model), now: .now)
            }
            reconcileTask = nil
        }
    }

    private func apply(_ snapshot: Snapshot, now: Date) async {
        if snapshot.call == nil { showsParticipants = false }
        ringStarts = ringStarts.filter { id, _ in snapshot.rings.contains { $0.id == id } }
        for ring in snapshot.rings where ringStarts[ring.id] == nil { ringStarts[ring.id] = now }
        let ring = snapshot.rings.first { now < ringStarts[$0.id, default: now] + Self.ringTimeout }
        CallKitManager.shared.ring(channelID: ring?.id, callerName: ring?.callerName ?? "")

        let candidates = ScheduledEventService.candidates(from: snapshot.events, settings: snapshot.settings, now: now)
        let desired = ActivityPriorityResolver.capped(ActivityPriorityResolver.resolve(
            settings: snapshot.settings, ongoingCallID: snapshot.call?.id, incomingCallID: ring?.id,
            events: candidates, serverListOrder: snapshot.guildOrder, now: now
        ))

        var incoming: [String: Wanted<IncomingCallAttributes>] = [:]
        var ongoing: [String: Wanted<OngoingCallAttributes>] = [:]
        var events: [String: Wanted<ScheduledEventAttributes>] = [:]
        for item in desired {
            switch item.kind {
            case .incomingCall(let id):
                guard let ring else { continue }
                incoming[id] = Wanted(IncomingCallAttributes(
                    callID: id, callerName: ring.callerName,
                    callerAvatarFile: await asset(ring.caller.avatarURL, owner: ring.caller.id),
                    isVideo: false, ringStartedAt: ringStarts[id, default: now]
                ), ActivityContent(
                    state: .init(isRinging: true), staleDate: ringStarts[id, default: now] + Self.ringTimeout,
                    relevanceScore: item.relevanceScore
                ))
            case .ongoingCall(let id):
                guard let call = snapshot.call else { continue }
                var participants: [CallParticipant] = []
                // Only the first four are drawn with a picture, and each one takes a share of the activity's 4 KB.
                for (index, person) in call.participants.enumerated() {
                    participants.append(CallParticipant(
                        id: person.id, avatar: index < 4 ? await inlineAvatar(person.avatarURL) : nil, name: person.name
                    ))
                }
                ongoing[id] = Wanted(OngoingCallAttributes(
                    callID: id, guildID: call.guildID, channelName: call.channelName,
                    guildName: call.guildID.flatMap { snapshot.guilds[$0]?.name }, startedAt: call.startedAt
                ), ActivityContent(state: .init(
                    participants: participants, speakingIDs: call.speakingIDs,
                    isMuted: call.isMuted, isDeafened: call.isDeafened,
                    isCameraOn: call.isCameraOn, isSpeakerOn: call.isSpeakerOn, inputLevel: call.inputLevel,
                    showsParticipants: showsParticipants
                ), staleDate: now + Self.callStaleAfter, relevanceScore: item.relevanceScore))
            case .event(let id, let guildID, let start, let status, let alsoIDs):
                guard let event = snapshot.events.first(where: { $0.id.description == id }) else { continue }
                let guild = snapshot.guilds[guildID]
                let others = alsoIDs.compactMap { otherID in
                    snapshot.events.first { $0.id.description == otherID }.map {
                        EventSummary(
                            id: otherID, name: $0.name, guildName: snapshot.guilds[$0.guildID.description]?.name ?? "",
                            start: $0.startTime, end: $0.endTime, status: $0.status == 2 ? .live : now >= $0.startTime ? .startingNow : .upcoming,
                            deepLink: LiveActivityDeepLink.channel(guildID: $0.guildID.description, channelID: LiveActivityDeepLink.eventsPath)
                        )
                    }
                }
                let channelID = event.channelID?.description
                // A guild or download missing on this pass must not erase an icon already shown.
                let icon = await inlineAvatar(guild?.iconURL, pixels: 56, maxBytes: 2_000)
                    ?? Activity<ScheduledEventAttributes>.activities
                        .first { $0.attributes.eventID == id }?.content.state.guildIcon
                events[id] = Wanted(ScheduledEventAttributes(
                    eventID: id, guildID: guildID, guildName: guild?.name ?? "",
                    eventName: event.name,
                    startDate: start, channelID: channelID,
                    deepLink: LiveActivityDeepLink.channel(guildID: guildID, channelID: LiveActivityDeepLink.eventsPath)
                ), ActivityContent(
                    state: .init(status: status, others: others, endDate: event.endTime, guildIcon: icon),
                    // A live event is stale once it should have ended, in case the app missed the update that ends it.
                    staleDate: status == .live ? event.endTime : start, relevanceScore: item.relevanceScore
                ))
            }
        }

        var wakes = [Date]()
        // The alert expands the Dynamic Island, the way a ringing call should.
        wakes += await sync(incoming, now: now, id: \.callID, alertOnStart: { attributes in
            AlertConfiguration(title: "Incoming call", body: "\(attributes.callerName) is calling", sound: .default)
        })
        wakes += await sync(ongoing, now: now, id: \.callID)
        // Until the gateway is ready the event list is empty, not authoritative: leave event activities and reminders alone.
        if snapshot.isReady {
            wakes += await syncEvents(events, snapshot: snapshot, now: now)
            eventService.scheduleReminders(
                for: snapshot.events, settings: snapshot.settings, guildNames: snapshot.guilds.mapValues(\.name), now: now
            )
        }

        removeUnreferencedAssets(keeping: incoming.values.map(\.attributes.callerAvatarFile))

        wakes += ringStarts.values.map { $0 + Self.ringTimeout }
        if !ongoing.isEmpty { wakes.append(now + Self.callStaleAfter / 2) }
        for candidate in candidates {
            let showAt = snapshot.settings.prefs(for: candidate.guildID).leadTime.showAt(for: candidate.start)
            wakes += [showAt, candidate.start]
        }
        wakes += snapshot.events.compactMap { $0.status == 2 ? $0.endTime : nil }
        scheduleWake(at: wakes.filter { $0 > now }.min())
    }

    private func syncEvents(_ events: [String: Wanted<ScheduledEventAttributes>], snapshot: Snapshot, now: Date) async -> [Date] {
        await sync(events, now: now, id: \.eventID, restartsWhen: { $0.startDate != $1.startDate }) { attributes in
            let event = snapshot.events.first { $0.id.description == attributes.eventID }
            let isOver = event?.status == 3
            let isFollowed = snapshot.settings.scheduledEventsEnabled && snapshot.settings.prefs(for: attributes.guildID).enabled
            // An event that simply finished stays on the Lock Screen briefly instead of vanishing.
            // A live event that ended is past its start, so the linger counts from now.
            return isOver && isFollowed
                ? .after(max(now, attributes.startDate) + ActivityPriorityResolver.finishedLinger) : .immediate
        }
    }

    /// Makes the live activities of one type match `wanted`, keyed by `id`. Returns when a throttled update is due.
    private func sync<A: ActivityAttributes & Sendable>(
        _ wanted: [String: Wanted<A>],
        now: Date,
        id: (A) -> String,
        restartsWhen changed: (A, A) -> Bool = { _, _ in false },
        dismissal: (A) -> ActivityUIDismissalPolicy = { _ in .immediate },
        alertOnStart alert: (A) -> AlertConfiguration? = { _ in nil }
    ) async -> [Date] where A.ContentState: Sendable {
        var missing = wanted
        var wakes: [Date] = []
        var kept = Set<String>(), restarted = Set<String>()
        for activity in Activity<A>.activities where [.pending, .active, .stale].contains(activity.activityState) {
            let key = id(activity.attributes)
            guard let target = missing[key], !changed(activity.attributes, target.attributes) else {
                // Duplicates and restarts end at once; only an unwanted activity follows `dismissal`.
                if wanted[key] != nil { restarted.insert(key) }
                await activity.end(nil, dismissalPolicy: wanted[key] == nil ? dismissal(activity.attributes) : .immediate)
                continue
            }
            missing[key] = nil
            kept.insert(key)
            let content = activity.content
            guard content.state != target.content.state || content.staleDate != target.content.staleDate
                || content.relevanceScore != target.content.relevanceScore else { continue }
            let allowedAt = lastUpdates[activity.id, default: .distantPast] + Self.updateInterval
            if now >= allowedAt {
                lastUpdates[activity.id] = now
                await activity.update(target.content)
            } else {
                wakes.append(allowedAt)
            }
        }
        let prefix = "\(A.self)/"
        live = live.filter { !$0.hasPrefix(prefix) }.union(kept.map { prefix + $0 })
        guard areActivitiesEnabled else { return wakes }
        // Running after the last pass, still wanted, and gone without being ended here: the user dismissed it.
        dismissed = dismissed.filter { !$0.hasPrefix(prefix) || wanted[String($0.dropFirst(prefix.count))] != nil }
        for key in missing.keys where live.contains(prefix + key) && !restarted.contains(key) { dismissed.insert(prefix + key) }
        for (key, target) in missing where !dismissed.contains(prefix + key) {
            // One iOS ended (the 8-hour limit) stays on the Lock Screen, where it would double its replacement.
            for old in Activity<A>.activities where old.activityState == .ended && id(old.attributes) == key {
                await old.end(nil, dismissalPolicy: .immediate)
            }
            do {
                let activity = try Activity.request(attributes: target.attributes, content: target.content)
                live.insert(prefix + key)
                lastStartError = nil
                if let alert = alert(target.attributes) { await activity.update(target.content, alertConfiguration: alert) }
            } catch {
                lastStartError = "\(A.self): \(error.localizedDescription)"
                Self.logger.error("Could not start \(String(describing: A.self), privacy: .public) \(key, privacy: .public): \(error)")
            }
        }
        return wakes
    }

    private func scheduleWake(at date: Date?) {
        wakeTask?.cancel()
        guard let date else { return }
        wakeTask = Task {
            if (try? await Task.sleep(for: .seconds(date.timeIntervalSinceNow))) != nil { reconcile() }
        }
    }

    /// Stores `url` named by its owner and Discord's image hash, so a changed image gets a new file.
    private func asset(_ url: URL?, owner: String) async -> String? {
        guard let url else { return nil }
        let file = "\(owner)-\(url.deletingPathExtension().lastPathComponent).png"
        if let failed = failedAssets[file], Date.now.timeIntervalSince(failed) < 10 { return nil }
        if let stored = await ActivityAssetStore.store(url, as: file) {
            failedAssets[file] = nil
            return stored
        }
        failedAssets[file] = .now
        // A picture that could not load yet, such as at the start of a call, is tried again rather than left out for good.
        Task {
            try? await Task.sleep(for: .seconds(11))
            reconcile()
        }
        return nil
    }

    private func inlineAvatar(_ url: URL?, pixels: Int = 40, maxBytes: Int = 500) async -> Data? {
        guard let url else { return nil }
        if let cached = inlineAvatars[url] { return cached }
        let key = url.absoluteString
        if let failed = failedAssets[key], Date.now.timeIntervalSince(failed) < 10 { return nil }
        guard let data = await ActivityAssetStore.compactIcon(url, pixels: pixels, maxBytes: maxBytes) else {
            failedAssets[key] = .now
            // Tried again rather than left out for good, such as when the network was not up yet at the start of a call.
            Task {
                try? await Task.sleep(for: .seconds(11))
                reconcile()
            }
            return nil
        }
        inlineAvatars[url] = data
        return data
    }

    /// Activities that have ended stay on screen until dismissed, so their images are kept too.
    private func removeUnreferencedAssets(keeping wanted: [String?]) {
        var referenced = Set(wanted.compactMap(\.self))
        for activity in Activity<IncomingCallAttributes>.activities {
            referenced.formUnion([activity.attributes.callerAvatarFile].compactMap(\.self))
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: ActivityAssetStore.directory.path())) ?? []
        ActivityAssetStore.remove(files.filter { !referenced.contains($0) }.map(Optional.some))
    }
}

private struct Wanted<A: ActivityAttributes & Sendable> where A.ContentState: Sendable {
    var attributes: A
    var content: ActivityContent<A.ContentState>

    init(_ attributes: A, _ content: ActivityContent<A.ContentState>) {
        self.attributes = attributes
        self.content = content
    }
}

/// Everything the activities are derived from, read in one place so observing it tracks exactly what a pass uses.
private struct Snapshot: Equatable, Sendable {
    struct Person: Equatable, Sendable {
        var id: String
        var avatarURL: URL?
        var name: String?
    }

    struct Ring: Equatable, Sendable {
        var id: String
        var caller: Person
        var callerName: String
    }

    struct Call: Equatable, Sendable {
        var id: String
        var guildID: String?
        var channelName: String
        var startedAt: Date
        var participants: [Person]
        var speakingIDs: Set<String>
        var isMuted: Bool
        var isDeafened: Bool
        var isCameraOn: Bool
        var isSpeakerOn: Bool
        var inputLevel: Int
    }

    struct GuildInfo: Equatable, Sendable {
        var name: String
        var iconURL: URL?
    }

    var settings: LiveActivitySettings
    var events: [InboxScheduledEvent]
    var guildOrder: [String]
    var guilds: [String: GuildInfo]
    var rings: [Ring]
    var call: Call?
    var isReady: Bool

    @MainActor
    init(_ model: AppModel) {
        let me = model.currentUser
        func user(_ id: UserID, in channel: Channel?) -> User? {
            id == me?.id ? me : model.membersByID[id]?.user ?? channel?.recipients.first { $0.id == id }
        }
        settings = LiveActivitySettingsStore.shared.settings
        if !settings.liveActivitiesEnabled {
            settings.ongoingCallEnabled = false
            settings.incomingCallEnabled = false
            settings.scheduledEventsEnabled = false
        }
        // CallKit shows the ring, not the Dynamic Island.
        settings.incomingCallEnabled = false
        isReady = model.connectionState == .ready
        events = model.inbox.scheduledEvents.events
        // Only what events and the call show is read: a pass runs on every change to anything read here.
        let shownGuilds = Set(events.map(\.guildID) + [model.activeVoiceChannel?.guildID].compactMap(\.self))
        guildOrder = events.isEmpty ? [] : model.serverRailItems.flatMap { item -> [GuildID] in
            switch item {
            case .guild(let id): [id]
            case .folder(let folder): folder.guildIDs
            }
        }.map(\.description)
        guilds = Dictionary(uniqueKeysWithValues: shownGuilds.compactMap { id in
            model.serverRailGuildsByID[id].map { (id.description, GuildInfo(name: $0.name, iconURL: $0.iconURL)) }
        })
        rings = model.incomingPrivateCalls.map { call in
            let channel = model.messagePresentationChannelsByID[call.channelID]
            let callerID = call.ongoingRings.first { $0.recipientID == me?.id }?.senderID
            let caller = callerID.flatMap { user($0, in: channel) }
            return Ring(
                id: call.channelID.description,
                caller: Person(id: callerID?.description ?? call.channelID.description, avatarURL: caller?.avatarURL),
                callerName: caller?.displayName ?? channel?.name ?? ""
            )
        }
        // A reconnect keeps the call: an activity ended in the background cannot be started again.
        guard [.connected, .reconnecting].contains(model.voiceSessionState), let channel = model.activeVoiceChannel,
              let startedAt = model.voiceConnectedAt else { return }
        // A DM call's existing participants arrive in its CALL_CREATE, not as voice-state updates.
        let present = Array(model.voiceStates.values) + (model.privateCallsByChannel[channel.id]?.voiceStates ?? [])
        var ids = Set(present.filter { $0.channelID == channel.id }.map(\.userID)).sorted()
        if let myID = me?.id {
            ids.removeAll { $0 == myID }
            ids.insert(myID, at: 0)
        }
        var speakingIDs = Set(model.voiceParticipants.filter(\.isSpeaking).map(\.userID))
        if model.isLocallySpeaking, let me { speakingIDs.insert(me.id.description) }
        // The island is hidden while the app is on screen, so its level meter only updates away from it. The level is
        // still read either way, which keeps it observed for when the app leaves the screen.
        let inputLevel = model.voiceInputLevel
        let showsLevel = !model.isVoiceMuted && UIApplication.shared.applicationState != .active
        call = Call(
            id: channel.id.description, guildID: channel.guildID?.description, channelName: channel.name,
            startedAt: startedAt,
            participants: ids.prefix(8).map {
                let person = user($0, in: channel)
                return Person(id: $0.description, avatarURL: person?.avatarURL, name: person?.displayName)
            },
            speakingIDs: speakingIDs, isMuted: model.isVoiceMuted, isDeafened: model.isVoiceDeafened,
            isCameraOn: model.isCameraEnabled, isSpeakerOn: AppModelCallController.isSpeakerOn,
            inputLevel: showsLevel ? inputLevel : 0
        )
    }
}
