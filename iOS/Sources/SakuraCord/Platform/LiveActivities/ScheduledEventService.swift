@testable import SakuraCordCore
import Foundation
import SakuraCordLiveActivityKit
import SakuraCordModels
import UserNotifications

/// Turns the gateway's scheduled events into activity candidates, and reminds the user
/// when an event's lead time begins, since an activity cannot be started while the app is suspended.
final class ScheduledEventService {
    private struct Reminder: Equatable {
        var eventID: String
        var guildID: String
        var fireDate: Date
        var title: String
        var body: String
    }

    /// iOS keeps at most 64 pending requests per app; the rest are left for the app's other notifications.
    private static let reminderLimit = 60
    private static let identifierPrefix = "event-"

    private var reminders: [Reminder]?
    private var schedulingTask: Task<Void, Never>?

    static func candidates(from events: [InboxScheduledEvent], settings: LiveActivitySettings, now: Date) -> [EventCandidate] {
        guard settings.scheduledEventsEnabled else { return [] }
        return events.compactMap { event in
            let guildID = event.guildID.description
            guard event.status == 1 || event.status == 2, settings.prefs(for: guildID).enabled else { return nil }
            // The gateway's end update may have been missed while suspended; a past end time is authoritative.
            if event.status == 2, let end = event.endTime, end <= now { return nil }
            return EventCandidate(id: event.id.description, guildID: guildID, start: event.startTime, isActive: event.status == 2)
        }
    }

    func scheduleReminders(
        for events: [InboxScheduledEvent], settings: LiveActivitySettings, guildNames: [String: String], now: Date
    ) {
        let next = settings.scheduledEventsEnabled ? Array(events.compactMap { event -> Reminder? in
            let guildID = event.guildID.description
            let prefs = settings.prefs(for: guildID)
            let fireDate = prefs.leadTime.showAt(for: event.startTime)
            guard event.status == 1, prefs.enabled, fireDate > now else { return nil }
            return Reminder(
                eventID: event.id.description, guildID: guildID, fireDate: fireDate, title: event.name,
                body: "Starts in \(prefs.leadTime.label) · \(guildNames[guildID] ?? "")"
            )
        }.sorted { $0.fireDate < $1.fireDate }.prefix(Self.reminderLimit)) : []
        guard next != reminders else { return }
        reminders = next
        let previous = schedulingTask
        schedulingTask = Task {
            await previous?.value
            await self.replacePending(with: next)
        }
    }

    /// Schedules everything again on the next pass, for a permission granted in Settings meanwhile.
    func invalidate() {
        reminders = nil
    }

    private func replacePending(with reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        let wanted = Set(reminders.map { Self.identifierPrefix + $0.eventID })
        let stale = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(Self.identifierPrefix) && !wanted.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        let status = await center.notificationSettings().authorizationStatus
        // Without permission, `invalidate()` on the next activation tries again.
        guard [.authorized, .provisional, .ephemeral].contains(status) else { return }
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.userInfo = ["liveActivityEventID": reminder.eventID, "guildID": reminder.guildID]
            // An interval, unlike calendar components, still fires at the right instant after a time-zone change.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, reminder.fireDate.timeIntervalSinceNow), repeats: false)
            do {
                try await center.add(UNNotificationRequest(
                    identifier: Self.identifierPrefix + reminder.eventID, content: content, trigger: trigger
                ))
            } catch {
                // Forgetting what was scheduled makes the next reconcile add it again.
                self.reminders = nil
            }
        }
    }
}
