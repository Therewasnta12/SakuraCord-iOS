@testable import SakuraCordCore
import AppIntents
import Intents
import Observation
import SakuraCordLiveActivityKit
import SakuraCordModels
import UIKit

/// Sets the Discord status while an iOS Focus is on and puts the previous one back when it ends.
/// The Focus Filter intent records what it wants in the App Group; this applies it once the account is ready.
@MainActor
final class FocusSync {
    static let shared = FocusSync()
    nonisolated static let defaults = LiveActivityAppGroup.defaults

    nonisolated enum Key {
        static let enabled = "focus-sync.enabled"
        static let focusedStatus = "focus-sync.focused-status"
        static let mutesNotifications = "focus-sync.mutes-notifications"
        static let filterActive = "focus-sync.filter-active"
        static let filterStatus = "focus-sync.filter-status"
        static let filterText = "focus-sync.filter-text"
        static let systemFocused = "focus-sync.system-focused"
        // What was on before the override, so it can be restored exactly.
        static let savedUserID = "focus-sync.saved-user"
        static let savedStatus = "focus-sync.saved-status"
        static let savedCustomText = "focus-sync.saved-custom-text"
        static let savedCustomEmojiID = "focus-sync.saved-custom-emoji-id"
        static let savedCustomEmojiName = "focus-sync.saved-custom-emoji-name"
        static let savedCustomExpiry = "focus-sync.saved-custom-expiry"
        static let appliedStatus = "focus-sync.applied-status"
        static let userOverrode = "focus-sync.user-overrode"
    }

    private var model: AppModel?
    private var pending: Task<Void, Never>?
    private var d: UserDefaults { Self.defaults }

    private init() {}

    /// Read off the main actor by the notification delegate.
    nonisolated static var mutesNotifications: Bool {
        defaults.bool(forKey: Key.enabled) && defaults.bool(forKey: Key.mutesNotifications)
            && (defaults.bool(forKey: Key.filterActive) || defaults.bool(forKey: Key.systemFocused))
    }

    var isFocused: Bool { d.bool(forKey: Key.filterActive) || d.bool(forKey: Key.systemFocused) }
    var appliedStatus: PresenceStatus? { d.string(forKey: Key.appliedStatus).flatMap(PresenceStatus.init) }

    func start(model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        for name in [UIApplication.didBecomeActiveNotification, UserDefaults.didChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { FocusSync.shared.refresh() }
            }
        }
        observeAccount()
        refresh()
    }

    /// Asks for Focus status access when the feature is turned on.
    static func requestAuthorization() async -> INFocusStatusAuthorizationStatus {
        await withCheckedContinuation { continuation in
            INFocusStatusCenter.default.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    /// Re-reads the system Focus and schedules a debounced reconcile.
    func refresh() {
        // Every preference write lands here. While the feature is off, only a status it still has to restore needs work.
        guard d.bool(forKey: Key.enabled) || d.string(forKey: Key.savedStatus) != nil else { return }
        let center = INFocusStatusCenter.default
        let focused = center.authorizationStatus == .authorized && center.focusStatus.isFocused == true
        if d.bool(forKey: Key.systemFocused) != focused { d.set(focused, forKey: Key.systemFocused) }
        pending?.cancel()
        pending = Task {
            // Focus can flip several times as schedules and filters settle.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await reconcile()
        }
    }

    /// A failed apply (settings not loaded, gateway down) retries when the account's status or user changes.
    private func observeAccount() {
        guard let model else { return }
        withObservationTracking {
            _ = model.currentStatus
            _ = model.currentUser?.id
        } onChange: {
            Task { @MainActor in
                FocusSync.shared.observeAccount()
                FocusSync.shared.refresh()
            }
        }
    }

    private func desiredStatus() -> (status: PresenceStatus, text: String?)? {
        guard d.bool(forKey: Key.enabled) else { return nil }
        if d.bool(forKey: Key.filterActive) {
            let text = d.string(forKey: Key.filterText)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (d.string(forKey: Key.filterStatus).flatMap(PresenceStatus.init) ?? .dnd, text?.isEmpty == false ? text : nil)
        }
        guard d.bool(forKey: Key.systemFocused) else { return nil }
        return (d.string(forKey: Key.focusedStatus).flatMap(PresenceStatus.init) ?? .dnd, nil)
    }

    private func reconcile() async {
        guard let model, let userID = model.currentUser?.id.description,
              model.currentStatus != .offline else { return }
        if let saved = d.string(forKey: Key.savedUserID), saved != userID {
            // Another account is active now; the override belonged to the one that was.
            clearSaved()
        }
        let desired = desiredStatus()
        let saved = d.string(forKey: Key.savedStatus).flatMap(PresenceStatus.init)
        if let applied = appliedStatus, model.currentStatus != applied, !d.bool(forKey: Key.userOverrode) {
            d.set(true, forKey: Key.userOverrode)
        }
        if let desired {
            if saved == nil {
                d.set(userID, forKey: Key.savedUserID)
                d.set(model.currentStatus.rawValue, forKey: Key.savedStatus)
                let custom = model.profileCustomStatus
                d.set(custom?.text, forKey: Key.savedCustomText)
                d.set(custom?.emojiID, forKey: Key.savedCustomEmojiID)
                d.set(custom?.emojiName, forKey: Key.savedCustomEmojiName)
                d.set(custom?.expiresAt, forKey: Key.savedCustomExpiry)
            }
            guard !d.bool(forKey: Key.userOverrode), appliedStatus != desired.status else { return }
            let custom = desired.text.map { ProfileCustomStatus(text: $0) } ?? model.profileCustomStatus
            if await apply(desired.status, custom: custom) { d.set(desired.status.rawValue, forKey: Key.appliedStatus) }
        } else if let saved {
            if !d.bool(forKey: Key.userOverrode) {
                let custom = d.string(forKey: Key.savedCustomText).map {
                    ProfileCustomStatus(
                        text: $0, emojiID: d.string(forKey: Key.savedCustomEmojiID),
                        emojiName: d.string(forKey: Key.savedCustomEmojiName),
                        expiresAt: d.object(forKey: Key.savedCustomExpiry) as? Date
                    )
                }
                guard await apply(saved, custom: custom) else { return }
            }
            clearSaved()
        }
    }

    private func apply(_ status: PresenceStatus, custom: ProfileCustomStatus?) async -> Bool {
        guard let model else { return false }
        do {
            // The provider sends the gateway presence update and saves the settings proto, so other devices see it too.
            try await model.provider.updateStatus(status)
            if custom != model.profileCustomStatus {
                _ = try await model.provider.updateProfileCustomStatus(custom)
            }
            // Reflected now so the next pass doesn't read the stale status as a manual change.
            model.applyCurrentStatus(status)
            return true
        } catch {
            return false
        }
    }

    private func clearSaved() {
        for key in [Key.savedUserID, Key.savedStatus, Key.savedCustomText, Key.savedCustomEmojiID,
                    Key.savedCustomEmojiName, Key.savedCustomExpiry, Key.appliedStatus, Key.userOverrode] {
            d.removeObject(forKey: key)
        }
    }
}

enum FocusStatusOption: String, AppEnum {
    case dnd, idle, invisible

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Status"
    static let caseDisplayRepresentations: [FocusStatusOption: DisplayRepresentation] = [
        .dnd: "Do Not Disturb", .idle: "Idle", .invisible: "Invisible",
    ]
}

struct SakuraCordFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "SakuraCord Status"
    static let description = IntentDescription("Sets your Discord status while this Focus is on and restores it afterward.")

    @Parameter(title: "Status", default: .dnd) var status: FocusStatusOption
    @Parameter(title: "Custom Status") var customStatus: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "SakuraCord Status", subtitle: "\(customStatus ?? status.rawValue.uppercased())")
    }

    @MainActor func perform() async throws -> some IntentResult {
        let defaults = FocusSync.defaults
        // iOS calls this again when the Focus ends; the Focus status says which one this is when access was granted.
        let center = INFocusStatusCenter.default
        var active = center.authorizationStatus != .authorized || center.focusStatus.isFocused == true
        if !active {
            // The Focus status can trail the call that reports it, which read an activation as the Focus ending.
            try? await Task.sleep(for: .milliseconds(700))
            active = center.focusStatus.isFocused == true
        }
        defaults.set(active, forKey: FocusSync.Key.filterActive)
        defaults.set(status.rawValue, forKey: FocusSync.Key.filterStatus)
        defaults.set(customStatus, forKey: FocusSync.Key.filterText)
        FocusSync.shared.refresh()
        return .result()
    }
}
