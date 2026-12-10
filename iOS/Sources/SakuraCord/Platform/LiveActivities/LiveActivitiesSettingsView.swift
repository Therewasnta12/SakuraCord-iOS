import ActivityKit
import Intents
import MediaPlayer
import SakuraCordLiveActivityKit
import SakuraCordModels
import SwiftUI

/// The phone's Live Activities page: which calls and server events show on the Lock Screen and in the Dynamic Island.
struct LiveActivitiesSettingsView: View {
    let model: AppModel
    let state: SettingsViewState
    @State private var activitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
    @Environment(\.openURL) private var openURL
    @AppStorage(AppleMusicPresence.enabledKey) private var sharesAppleMusic = false
    @AppStorage(FocusSync.Key.enabled, store: FocusSync.defaults) private var syncsFocus = false
    @AppStorage(FocusSync.Key.focusedStatus, store: FocusSync.defaults) private var focusedStatus = PresenceStatus.dnd
    @AppStorage(FocusSync.Key.mutesNotifications, store: FocusSync.defaults) private var mutesWhileFocused = false
    @State private var focusAuthorization = INFocusStatusCenter.default.authorizationStatus

    private var focusSyncSection: some View {
        Section {
            Toggle("Sync status with Focus", isOn: $syncsFocus)
                .disabled(focusAuthorization == .denied || focusAuthorization == .restricted)
                .onChange(of: syncsFocus) { _, on in
                    if on, focusAuthorization == .notDetermined {
                        Task { focusAuthorization = await FocusSync.requestAuthorization() }
                    }
                    FocusSync.shared.refresh()
                }
            if focusAuthorization == .denied || focusAuthorization == .restricted {
                Label("SakuraCord can't see your Focus. Allow Focus Status for SakuraCord in iOS Settings.", systemImage: "exclamationmark.triangle.fill")
            }
            Picker("Status while focused", selection: $focusedStatus) {
                Text("Do Not Disturb").tag(PresenceStatus.dnd)
                Text("Idle").tag(PresenceStatus.idle)
                Text("Invisible").tag(PresenceStatus.invisible)
            }
            .disabled(!syncsFocus)
            Toggle("Mute SakuraCord notifications while focused", isOn: $mutesWhileFocused)
                .disabled(!syncsFocus)
            if syncsFocus, FocusSync.shared.isFocused {
                LabeledContent("Now", value: FocusSync.shared.appliedStatus.map { "Focused — status set to \($0.focusLabel)" } ?? "Focused")
            }
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .accessibilityHint("Opens iOS Settings, where Focus Status and Focus Filters are set.")
        } header: {
            Text("Focus Sync")
        } footer: {
            Text("Sets your Discord status while a Focus is on and restores it when the Focus ends. To pick a status per Focus, add the SakuraCord Status filter in Settings > Focus > a Focus > Focus Filters.")
        }
    }

    var body: some View {
        @Bindable var store = LiveActivitySettingsStore.shared
        SettingsPageForm(page: .liveActivities, state: state) {
            if !activitiesEnabled {
                Section {
                    Label("Live Activities are turned off in iOS Settings.", systemImage: "exclamationmark.triangle.fill")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .accessibilityHint("Opens SakuraCord in the iOS Settings app, where Live Activities can be turned on.")
                }
            }

            Section {
                Toggle("Live Activities", isOn: $store.settings.liveActivitiesEnabled)
            } footer: {
                Text("Shows calls and scheduled server events on the Lock Screen and in the Dynamic Island.")
            }

            Section {
                Toggle("Share Apple Music", isOn: $sharesAppleMusic)
                    .onChange(of: sharesAppleMusic) { _, on in
                        if on { MPMediaLibrary.requestAuthorization { _ in } }
                    }
            } header: {
                Text("Listening Status")
            } footer: {
                Text("Shows the song playing in Apple Music as your Discord status. iOS doesn't let apps see Spotify or other music apps.")
            }

            focusSyncSection

            Section("Calls") {
                Toggle(isOn: $store.settings.ongoingCallEnabled) {
                    Text("Ongoing call")
                    Text("Shows the server, who's talking and your call time, with mute, deafen, camera, speaker and hang up.")
                }
                Toggle(isOn: $store.settings.incomingCallEnabled) {
                    Text("Incoming call")
                    Text("Shows who is calling with Accept and Decline.")
                }
            }
            .disabled(!store.settings.liveActivitiesEnabled)

            Section {
                NavigationLink {
                    LiveActivityServerEventsView(model: model, guilds: guilds, guildsWithEvents: guildsWithEvents)
                } label: {
                    LabeledContent("Scheduled server events", value: eventsSummary)
                }
            } footer: {
                Text("Calls always come first. Choose which servers' events show and in what order.")
            }
            .disabled(!store.settings.liveActivitiesEnabled)
        }
        .tint(PadAccent.vivid)
        .task {
            for await enabled in ActivityAuthorizationInfo().activityEnablementUpdates { activitiesEnabled = enabled }
        }
    }

    /// Every server, in the order of the server list, folders opened in place.
    private var guilds: [Guild] {
        model.serverRailItems
            .flatMap { item -> [GuildID] in
                switch item {
                case .guild(let id): [id]
                case .folder(let folder): folder.guildIDs
                }
            }
            .compactMap { model.serverRailGuildsByID[$0] }
    }

    private var eventsSummary: String {
        let settings = LiveActivitySettingsStore.shared.settings
        guard settings.scheduledEventsEnabled else { return String(localized: "Off") }
        let count = guilds.filter { settings.prefs(for: $0.id.description).enabled }.count
        return count == 0 ? String(localized: "No servers") : count == 1 ? String(localized: "1 server") : String(localized: "\(count) servers")
    }

    /// Servers with an event that is live or has yet to start, the only ones that can show an activity.
    private var guildsWithEvents: Set<GuildID> {
        let now = Date.now
        return Set(model.inbox.scheduledEvents.events
            .filter { $0.status == 2 || ($0.status == 1 && $0.startTime > now) }
            .map(\.guildID))
    }
}

private extension PresenceStatus {
    var focusLabel: String {
        switch self {
        case .dnd: "DND"
        case .idle: "Idle"
        case .invisible: "Invisible"
        case .online: "Online"
        case .offline: "Offline"
        }
    }
}
