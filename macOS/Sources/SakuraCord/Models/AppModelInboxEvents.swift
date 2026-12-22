import DiscordProtocol
import Foundation
import SakuraCordModels
import SakuraKit

extension AppModel {
    func consumeInboxEvent(_ event: ClientEvent) -> Bool {
        switch event {
        case .inboxMentionDismissed(let id): removeInboxMessage(id)
        case .inboxScheduledEventsChanged(let events): reconcileInboxEvents(events)
        case .inboxSettingsChanged(let settings): applyInboxSettings(settings)
        default: return false
        }
        return true
    }

    func inboxEventCandidates(guildPositions: [GuildID: Int]) -> [InboxUnreadCandidate] {
        (snapshot?.guilds ?? []).compactMap { guild in
            let settings = snapshot?.notificationSettings.first { $0.guildID == guild.id }
            guard settings?.muteScheduledEvents != true,
                  !(settings?.isMuted == true && (settings?.muteConfiguration?.isActive() ?? true)),
                  let state = inbox.scheduledEvents.readStates[guild.id], let newest = state.latestID else { return nil }
            let boundary = state.lastAcknowledgedID ?? guild.joinedAt.map(ScheduledEventID.init(timestamp:))
            guard let boundary, boundary < newest else { return nil }
            let group = InboxUnreadGroup(
                channelID: ChannelID(rawValue: guild.id.rawValue), guildID: guild.id,
                title: "Events", subtitle: guild.name,
                oldestReadMessageID: MessageID(rawValue: boundary.rawValue),
                newestUnreadMessageID: MessageID(rawValue: newest.rawValue), mentionCount: state.mentionCount,
                isEvents: true,
                isCollapsed: inbox.settings.collapsedEventGuildIDs.contains(guild.id)
            )
            return InboxUnreadCandidate(group: group, rank: 5, guild: guildPositions[guild.id] ?? .max, position: .max)
        }
    }

    func loadInboxEvents(_ group: InboxUnreadGroup, session: AppModelAccountSession, generation: UInt64) async throws {
        guard let guildID = group.guildID else { return }
        let interests = try await session.client.inbox.inboxEventInterests(in: guildID)
        guard !Task.isCancelled, isCurrentAccountSession(session), inbox.generation == generation,
              let index = inbox.groups.firstIndex(where: { $0.id == group.id }) else { return }
        applyInboxEventInterests(interests, in: guildID)
        inbox.groups[index].events = visibleInboxEvents(for: group)
        inbox.groups[index].isLoaded = true
        inbox.groups[index].needsRevalidation = false
    }

    private func applyInboxEventInterests(_ interests: Set<ScheduledEventID>, in guildID: GuildID) {
        for index in inbox.scheduledEvents.events.indices where inbox.scheduledEvents.events[index].guildID == guildID {
            inbox.scheduledEvents.events[index].isInterested = interests.contains(inbox.scheduledEvents.events[index].id)
        }
    }

    func scheduledEvent(for invite: ServerInvite) -> InboxScheduledEvent? {
        inbox.scheduledEvents.events.first { $0.id == invite.reference.eventID && $0.guildID == invite.guildID }
    }

    /// Shows an event's details from anywhere, not only from the Inbox.
    func presentScheduledEvent(_ event: InboxScheduledEvent) {
        inbox.selectedEvent = event
        // READY omits the account's own interest, which the Inbox otherwise loads with its event group.
        startAccountChildTask(account: accountSession()) { model, account in
            guard let interests = try? await account.client.inbox.inboxEventInterests(in: event.guildID),
                  model.isCurrentAccountSession(account), model.inbox.eventInterestTasks[event.id] == nil else { return }
            model.applyInboxEventInterests(interests, in: event.guildID)
            model.reconcileInboxEvents(model.inbox.scheduledEvents)
        }
    }

    func visibleInboxEvents(for group: InboxUnreadGroup) -> [InboxScheduledEvent] {
        inbox.scheduledEvents.events.filter {
            $0.guildID == group.guildID && ($0.status == 1 || $0.status == 2)
                && $0.id.rawValue > (group.oldestReadMessageID?.rawValue ?? 0)
                && $0.id.rawValue <= group.newestUnreadMessageID.rawValue
        }.sorted { $0.id < $1.id }
    }

    func reconcileInboxEvents(_ state: InboxScheduledEvents) {
        var next = state
        for (guildID, pending) in inbox.pendingEventAcknowledgements {
            guard next.readStates[guildID]?.lastAcknowledgedID != pending,
                  var retained = inbox.scheduledEvents.readStates[guildID] else { continue }
            retained.latestID = next.readStates[guildID]?.latestID ?? retained.latestID
            retained.version = next.readStates[guildID]?.version ?? retained.version
            next.readStates[guildID] = retained
        }
        let eventsChanged = next.events != inbox.scheduledEvents.events
        inbox.scheduledEvents = next
        if eventsChanged { serverInvites.changed() }
        if let selected = inbox.selectedEvent {
            inbox.selectedEvent = next.events.first { $0.id == selected.id }
        }
        guard inbox.isPresented else { return }
        for index in inbox.groups.indices where inbox.groups[index].isEvents && inbox.groups[index].isLoaded {
            inbox.groups[index].events = visibleInboxEvents(for: inbox.groups[index])
        }
        inbox.groups.removeAll { group in
            guard group.isEvents, let guildID = group.guildID,
                  !inbox.locallyUndoneEventGuilds.contains(guildID),
                  let boundary = next.readStates[guildID]?.lastAcknowledgedID else { return false }
            return boundary.rawValue >= group.newestUnreadMessageID.rawValue
        }
        publishInbox()
        dismissEmptyInboxGroups()
    }

    func markInboxEventGroupRead(_ group: InboxUnreadGroup) {
        guard let guildID = group.guildID else { return }
        inbox.locallyUndoneEventGuilds.remove(guildID)
        enqueueInboxEventAcknowledgement(group, through: ScheduledEventID(rawValue: group.newestUnreadMessageID.rawValue))
        publishInbox()
        loadMoreInbox()
    }

    func undoInboxEventRead(_ group: InboxUnreadGroup) {
        guard let guildID = group.guildID, let boundary = group.oldestReadMessageID else { return }
        let state = inbox.scheduledEvents.readStates[guildID]
        // Discord restores the card locally when the event read state is already
        // fully acknowledged. It only persists Undo while newer events remain.
        if state?.latestID != state?.lastAcknowledgedID {
            enqueueInboxEventAcknowledgement(group, through: ScheduledEventID(rawValue: boundary.rawValue))
        } else {
            inbox.locallyUndoneEventGuilds.insert(guildID)
        }
        restoreInboxGroup(group)
        publishInbox()
    }

    private func enqueueInboxEventAcknowledgement(_ group: InboxUnreadGroup, through boundary: ScheduledEventID) {
        guard let guildID = group.guildID else { return }
        let session = accountSession()
        let previousTask = inbox.eventMutationTasks[guildID]
        let previousState = inbox.scheduledEvents.readStates[guildID]
        var optimistic = previousState ?? InboxEventReadState()
        optimistic.lastAcknowledgedID = boundary
        optimistic.mentionCount = 0
        inbox.scheduledEvents.readStates[guildID] = optimistic
        inbox.pendingEventAcknowledgements[guildID] = boundary
        inbox.eventMutationTasks[guildID] = Task { [weak self] in
            await previousTask?.value
            guard let self, !Task.isCancelled, isCurrentAccountSession(session) else { return }
            do {
                try await session.client.inbox.acknowledgeInboxEvents(in: guildID, through: boundary)
            } catch {
                guard isCurrentAccountSession(session), inbox.pendingEventAcknowledgements[guildID] == boundary else { return }
                inbox.scheduledEvents.readStates[guildID] = previousState
                restoreInboxGroup(group)
                inbox.undoGroups.removeAll { $0.id == group.id }
                inbox.errorMessage = error.localizedDescription
                publishInbox()
            }
            guard isCurrentAccountSession(session), inbox.pendingEventAcknowledgements[guildID] == boundary else { return }
            inbox.pendingEventAcknowledgements[guildID] = nil
            inbox.eventMutationTasks[guildID] = nil
        }
    }

    func setInboxEventInterest(_ interested: Bool, event: InboxScheduledEvent) {
        guard inbox.eventInterestTasks[event.id] == nil else { return }
        let session = accountSession()
        inbox.eventInterestTasks[event.id] = Task { [weak self] in
            guard let self else { return }
            do {
                try await session.client.inbox.setInboxEventInterested(interested, event: event)
                guard isCurrentAccountSession(session) else { return }
                if let index = inbox.scheduledEvents.events.firstIndex(where: { $0.id == event.id }) {
                    inbox.scheduledEvents.events[index].isInterested = interested
                }
                reconcileInboxEvents(inbox.scheduledEvents)
            } catch {
                guard isCurrentAccountSession(session) else { return }
                inbox.errorMessage = error.localizedDescription
            }
            inbox.eventInterestTasks[event.id] = nil
        }
    }
}
