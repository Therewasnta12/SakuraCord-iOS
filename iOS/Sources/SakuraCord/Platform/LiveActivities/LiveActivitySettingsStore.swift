@testable import SakuraCordCore
import Foundation
import Observation
import SakuraCordLiveActivityKit

/// The Live Activities settings, kept in the App Group so the widget reads the same values.
@MainActor
@Observable
final class LiveActivitySettingsStore {
    static let shared = LiveActivitySettingsStore()
    private static let key = "liveActivities.settings"

    var settings: LiveActivitySettings {
        didSet {
            guard settings != oldValue else { return }
            scheduleSave()
            onChange?()
        }
    }

    /// The manager reconciles on every change, rather than every view observing it.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private init() {
        settings = LiveActivityAppGroup.defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(LiveActivitySettings.self, from: $0) } ?? LiveActivitySettings()
    }

    func prefs(for guildID: String) -> ServerEventPrefs { settings.prefs(for: guildID) }

    func setPrefs(_ prefs: ServerEventPrefs, for guildID: String) {
        settings.servers[guildID] = prefs
        if prefs.enabled, !settings.serverOrder.contains(guildID) { settings.serverOrder.append(guildID) }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled, let data = try? JSONEncoder().encode(settings) else { return }
            LiveActivityAppGroup.defaults.set(data, forKey: Self.key)
        }
    }
}
