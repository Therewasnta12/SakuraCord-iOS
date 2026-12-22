@testable import SakuraCordCore
import SakuraCordLiveActivityKit
import SakuraCordModels
import SwiftUI

/// Which servers' scheduled events show, and the order they win the Dynamic Island in.
struct LiveActivityServerEventsView: View {
    let model: AppModel
    let guilds: [Guild]
    let guildsWithEvents: Set<GuildID>
    @State private var filter = ""
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 28

    var body: some View {
        @Bindable var store = LiveActivitySettingsStore.shared
        SettingsForm {
            Section {
                Toggle("Scheduled events", isOn: $store.settings.scheduledEventsEnabled)
                    .accessibilityHint("Shows scheduled events from the servers turned on below.")
            }

            Group {
                priorityFlow(store: store)
                Section {
                    if guilds.count > 10 {
                        TextField("Filter servers", text: $filter)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Filter servers by name")
                    }
                    ForEach(filteredGuilds) { guild in
                        ServerEventRow(guild: guild, hasUpcomingEvent: guildsWithEvents.contains(guild.id))
                    }
                } header: {
                    Text("Servers")
                } footer: {
                    Text("Only servers you turn on will show events. Events appear this long before they start.")
                }
            }
            .disabled(!store.settings.scheduledEventsEnabled)
        }
        .navigationTitle("Server events")
        .containerBackground(for: .navigation) { SakuraCordThemeBackground() }
        .tint(PadAccent.vivid)
    }

    /// The enabled servers from top priority to lowest, drawn as a chain you reorder by dragging.
    @ViewBuilder private func priorityFlow(store: LiveActivitySettingsStore) -> some View {
        let ordered = orderedGuilds(store.settings)
        Section {
            if ordered.isEmpty {
                Text("Turn on a server below to put it in the order.").foregroundStyle(.secondary)
            }
            ForEach(Array(ordered.enumerated()), id: \.element.id) { index, guild in
                HStack(spacing: 12) {
                    Text("\(index + 1)").font(.callout.monospacedDigit().weight(.semibold))
                        .foregroundStyle(PadAccent.vivid).frame(minWidth: 20)
                    GuildIconView(name: guild.name, iconURL: guild.iconURL, size: iconSize, cornerRadius: iconSize / 2, animates: false)
                        .accessibilityHidden(true)
                    Text(guild.name).lineLimit(2)
                    Spacer(minLength: 0)
                    moveButton("chevron.up", "Move up", index > 0) { move(guild.id.description, in: ordered, by: -1, store: store) }
                    moveButton("chevron.down", "Move down", index < ordered.count - 1) { move(guild.id.description, in: ordered, by: 1, store: store) }
                }
                .buttonStyle(.borderless)
                .accessibilityElement(children: .contain)
            }
        } header: {
            Text("Priority")
        } footer: {
            Text("An event starting within 30 minutes comes first. Events starting within 15 minutes of each other share one activity led by the higher server, and the rest show when it is expanded.")
        }
    }

    private func moveButton(_ symbol: String, _ label: LocalizedStringKey, _ enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 32, height: 32) }
            .disabled(!enabled)
            .accessibilityLabel(label)
    }

    private func move(_ id: String, in ordered: [Guild], by offset: Int, store: LiveActivitySettingsStore) {
        var ids = ordered.map(\.id.description)
        guard let from = ids.firstIndex(of: id) else { return }
        ids.swapAt(from, from + offset)
        withAnimation(.snappy) { store.settings.serverOrder = ids + store.settings.serverOrder.filter { !ids.contains($0) } }
    }

    private var filteredGuilds: [Guild] {
        filter.isEmpty ? guilds : guilds.filter { $0.name.localizedStandardContains(filter) }
    }

    /// The servers turned on, highest priority first; servers not yet ordered follow the server list.
    private func orderedGuilds(_ settings: LiveActivitySettings) -> [Guild] {
        let byID = Dictionary(guilds.map { ($0.id.description, $0) }, uniquingKeysWith: { first, _ in first })
        let listed = guilds.map(\.id.description).filter { !settings.serverOrder.contains($0) }
        return (settings.serverOrder + listed).filter { settings.prefs(for: $0).enabled }.compactMap { byID[$0] }
    }
}
