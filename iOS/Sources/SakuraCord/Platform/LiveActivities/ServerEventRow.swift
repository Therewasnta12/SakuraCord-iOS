@testable import SakuraCordCore
import SakuraCordLiveActivityKit
import SakuraCordModels
import SwiftUI

/// One server's switch for its scheduled events, and once on, how early they show.
struct ServerEventRow: View {
    let guild: Guild
    let hasUpcomingEvent: Bool
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 32
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let store = LiveActivitySettingsStore.shared
        let id = guild.id.description
        let prefs = store.prefs(for: id)
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { prefs.enabled },
                set: { enabled in
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth) {
                        store.setPrefs(ServerEventPrefs(enabled: enabled, leadTime: prefs.leadTime), for: id)
                    }
                }
            )) {
                HStack(spacing: 12) {
                    GuildIconView(name: guild.name, iconURL: guild.iconURL, size: iconSize, cornerRadius: iconSize / 2, animates: false)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guild.name).lineLimit(2)
                        if !hasUpcomingEvent {
                            Text("No upcoming events")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .accessibilityHint("Shows this server's scheduled events as Live Activities.")

            if prefs.enabled {
                Picker("Show activity", selection: Binding(
                    get: { prefs.leadTime },
                    set: { store.setPrefs(ServerEventPrefs(enabled: true, leadTime: $0), for: id) }
                )) {
                    ForEach(LeadTime.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Show activity before an event in \(guild.name)")
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}
