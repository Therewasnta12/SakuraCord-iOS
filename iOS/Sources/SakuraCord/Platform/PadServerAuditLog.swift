import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// What Discord's audit log action numbers mean. Numbers it adds later still show, as "Other Change".
enum PadServerAuditAction {
    struct Kind: Hashable { var id: Int; var title: String; var symbol: String }

    static let groups: [(title: String, kinds: [Kind])] = [
        ("Members", kinds("person.fill", [
            (20, "Kicked Member"), (21, "Pruned Members"), (22, "Banned Member"), (23, "Unbanned Member"), (24, "Updated Member"),
            (25, "Changed Member’s Roles"), (26, "Moved in Voice"), (27, "Disconnected from Voice"), (28, "Added Bot")
        ])),
        ("Messages", kinds("text.bubble.fill", [
            (72, "Deleted Messages"), (73, "Deleted Many Messages"), (74, "Pinned Message"), (75, "Unpinned Message")
        ])),
        ("AutoMod", kinds("shield.fill", [
            (140, "Created AutoMod Rule"), (141, "Updated AutoMod Rule"), (142, "Deleted AutoMod Rule"), (143, "AutoMod Blocked Message"),
            (144, "AutoMod Sent Alert"), (145, "AutoMod Timed Out Member"), (146, "AutoMod Quarantined Member")
        ])),
        ("Roles", kinds("person.badge.key.fill", [
            (30, "Created Role"), (31, "Updated Role"), (32, "Deleted Role"), (33, "Reordered Roles")
        ])),
        ("Channels", kinds("number", [
            (10, "Created Channel"), (11, "Updated Channel"), (12, "Deleted Channel"), (13, "Added Channel Permissions"),
            (14, "Updated Channel Permissions"), (15, "Removed Channel Permissions"), (16, "Reordered Channels"),
            (110, "Created Thread"), (111, "Updated Thread"), (112, "Deleted Thread"),
            (83, "Started Stage"), (84, "Updated Stage"), (85, "Ended Stage"), (192, "Set Voice Status"), (193, "Cleared Voice Status")
        ])),
        ("Server", kinds("gearshape.fill", [
            (1, "Updated Server"), (40, "Created Invite"), (41, "Updated Invite"), (42, "Deleted Invite"),
            (100, "Created Event"), (101, "Updated Event"), (102, "Cancelled Event"),
            (163, "Created Onboarding Question"), (164, "Updated Onboarding Question"), (165, "Deleted Onboarding Question"),
            (166, "Set Up Onboarding"), (167, "Updated Onboarding"), (190, "Set Up Server Guide"), (191, "Updated Server Guide")
        ])),
        ("Emoji, Stickers & Apps", kinds("puzzlepiece.fill", [
            (60, "Added Emoji"), (61, "Updated Emoji"), (62, "Deleted Emoji"), (90, "Added Sticker"), (91, "Updated Sticker"),
            (92, "Deleted Sticker"), (130, "Added Sound"), (131, "Updated Sound"), (132, "Deleted Sound"),
            (50, "Created Webhook"), (51, "Updated Webhook"), (52, "Deleted Webhook"), (80, "Added Integration"),
            (81, "Updated Integration"), (82, "Removed Integration"), (121, "Changed Command Permissions")
        ]))
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: groups.flatMap(\.kinds).map { ($0.id, $0) })

    static func kind(_ entry: ServerAuditLogEntry) -> Kind {
        // Discord files timeouts under a plain member update.
        if entry.actionType == 24, let change = entry.changes.first(where: { $0.key == "communication_disabled_until" }) {
            return Kind(id: 24, title: change.newValue == nil ? "Ended Timeout" : "Timed Out Member", symbol: "clock.fill")
        }
        return byID[entry.actionType] ?? Kind(id: entry.actionType, title: "Other Change", symbol: "questionmark")
    }

    static func isModeration(_ entry: ServerAuditLogEntry) -> Bool {
        switch entry.actionType {
        case 20 ... 23, 26, 27, 72, 73, 143 ... 146: true
        case 24: entry.changes.contains { $0.key == "communication_disabled_until" }
        default: false
        }
    }

    private static func kinds(_ symbol: String, _ values: [(Int, String)]) -> [Kind] {
        values.map { Kind(id: $0.0, title: $0.1, symbol: symbol) }
    }
}

extension PadServerAdmin {
    func actorName(of entry: ServerAuditLogEntry) -> String {
        entry.userID.map { user($0)?.displayName ?? "Unknown user" } ?? "Discord"
    }

    /// The name behind an ID in the log, when this server still has it.
    func auditName(_ id: String) -> String? {
        if let id = UserID(id), let user = user(id) { return user.displayName }
        if let id = RoleID(id), let role = model.guildRoles.first(where: { $0.id == id }) { return role.name }
        if let id = ChannelID(id), let channel = channel(id) { return "#\(channel.name)" }
        return nil
    }

    func targetName(of entry: ServerAuditLogEntry) -> String? {
        if entry.actionType == 1 { return guild?.name }
        return entry.targetID.flatMap(auditName)
            // Something deleted keeps its name only in the change itself.
            ?? entry.changes.first { $0.key == "name" }.flatMap { $0.newValue ?? $0.oldValue }
            ?? entry.options["role_name"]
    }

    /// Remembers who appears in a page, so rows show names instead of numbers.
    func auditPage(_ query: ServerAuditLogQuery) async throws -> [ServerAuditLogEntry] {
        let page = try await provider.serverAuditLog(in: guildID, query: query)
        remember(page.users)
        return page.entries
    }
}

struct PadServerAuditRow: View {
    let session: PadServerAdmin
    let entry: ServerAuditLogEntry

    var body: some View {
        let kind = PadServerAuditAction.kind(entry)
        NavigationLink(value: PadServerAdminRoute.auditEntry(entry)) {
            HStack(spacing: 12) {
                Image(systemName: kind.symbol).foregroundStyle(PadAccent.vivid).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).font(.subheadline.weight(.semibold))
                    Text([session.actorName(of: entry), session.targetName(of: entry)].compactMap(\.self).joined(separator: " → "))
                        .font(.caption)
                    if let reason = entry.reason { Text("“\(reason)”").font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    Text(entry.date, format: .dateTime.day().month().hour().minute()).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The latest entries on a page about something else, with the way to the whole log.
struct PadServerAuditPreview: View {
    let session: PadServerAdmin
    let target: UserID?
    let title: String
    @State private var entries: [ServerAuditLogEntry]?
    @State private var error: String?

    var body: some View {
        Section {
            if let entries {
                ForEach(entries.prefix(5)) { PadServerAuditRow(session: session, entry: $0) }
                if entries.isEmpty { Text("Nothing in the last 45 days").foregroundStyle(.secondary) }
                if target != nil, entries.count > 5 {
                    NavigationLink("Show All", value: PadServerAdminRoute.auditLog(target))
                }
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        } header: {
            Text(title)
        }
        .task(id: session.revision) {
            do {
                let page = try await session.auditPage(ServerAuditLogQuery(targetID: target))
                entries = target == nil ? page.filter(PadServerAuditAction.isModeration) : page
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

struct PadServerAuditLogPage: View {
    let session: PadServerAdmin
    @State private var entries: [ServerAuditLogEntry] = []
    @State private var query: ServerAuditLogQuery
    @State private var hasMore = true
    @State private var isLoading = false
    /// Advances with each fresh start, so a page still loading for earlier filters is dropped.
    @State private var generation = 0
    @State private var error: String?
    @State private var search = ""
    @State private var usesDates = false
    @State private var from = Date.now.addingTimeInterval(-7 * 86400)
    @State private var to = Date.now

    init(session: PadServerAdmin, target: UserID?) {
        self.session = session
        _query = State(initialValue: ServerAuditLogQuery(targetID: target))
    }

    /// Discord filters by action and people, and pages back from a point in time; the rest is matched here.
    private var request: ServerAuditLogQuery {
        var request = query
        if usesDates, let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: to)) {
            request.before = AuditLogEntryID(timestamp: nextDay)
        }
        return request
    }

    private var earliest: Date { usesDates ? Calendar.current.startOfDay(for: from) : .distantPast }

    private var shown: [ServerAuditLogEntry] {
        entries.filter { entry in
            guard entry.date >= earliest else { return false }
            guard !search.isEmpty else { return true }
            return [
                PadServerAuditAction.kind(entry).title, session.actorName(of: entry), session.targetName(of: entry), entry.reason
            ].contains { $0?.localizedCaseInsensitiveContains(search) == true }
        }
    }

    private var people: [User] {
        session.users.values.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    var body: some View {
        PadServerAdminForm {
            Section {
                DisclosureGroup("Filters") {
                    Picker("Action", selection: $query.actionType) {
                        Text("Any").tag(Int?.none)
                        ForEach(PadServerAuditAction.groups, id: \.title) { group in
                            Section(group.title) { ForEach(group.kinds, id: \.id) { Text($0.title).tag(Int?.some($0.id)) } }
                        }
                    }
                    person("Moderator", selection: $query.userID)
                    person("Affected Member", selection: $query.targetID)
                    Toggle("Between Dates", isOn: $usesDates)
                    if usesDates {
                        DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
                        DatePicker("To", selection: $to, in: from ... Date.now, displayedComponents: .date)
                    }
                }
            }
            Section {
                ForEach(shown) { PadServerAuditRow(session: session, entry: $0) }
                if isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let error {
                    Button("Couldn’t load. Try again.") { Task { await loadMore() } }
                    Text(error).font(.caption).foregroundStyle(.secondary)
                } else {
                    if shown.isEmpty { Text("No matching entries").foregroundStyle(.secondary) }
                    if hasMore { Button("Load Older") { Task { await loadMore() } } }
                }
            } footer: {
                Text("Discord keeps 45 days. Search covers the entries loaded so far.")
            }
        }
        .navigationTitle("Audit Log")
        .searchable(text: $search)
        .refreshable { await reload() }
        .task(id: request) { await reload() }
    }

    private func person(_ title: String, selection: Binding<UserID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Anyone").tag(UserID?.none)
            if let id = selection.wrappedValue, session.users[id] == nil {
                Text(session.user(id)?.displayName ?? "Selected member").tag(UserID?.some(id))
            }
            ForEach(people) { Text($0.displayName).tag(UserID?.some($0.id)) }
        }
    }

    private func reload() async {
        generation += 1
        entries = []
        hasMore = true
        isLoading = false
        await loadMore()
    }

    private func loadMore() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        let started = generation
        var page = request
        if let last = entries.last { page.before = last.id }
        do {
            let found = try await session.auditPage(page)
            guard started == generation else { return }
            entries += found
            hasMore = found.count == ServerAuditLogPage.size && (found.last?.date ?? .distantPast) >= earliest
        } catch {
            guard started == generation, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}

struct PadServerAuditEntryPage: View {
    let session: PadServerAdmin
    let entry: ServerAuditLogEntry

    var body: some View {
        let kind = PadServerAuditAction.kind(entry)
        PadServerAdminForm {
            Section {
                LabeledContent("By", value: session.actorName(of: entry))
                if let target = session.targetName(of: entry) ?? entry.targetID { LabeledContent("Affected", value: target) }
                LabeledContent("When", value: entry.date.formatted(date: .complete, time: .standard))
                if let channel = entry.options["channel_id"] { LabeledContent("Channel", value: session.auditName(channel) ?? channel) }
                if let count = entry.options["count"] { LabeledContent("Count", value: count) }
                if let days = entry.options["delete_member_days"] { LabeledContent("Inactive Days", value: days) }
                if let rule = entry.options["auto_moderation_rule_name"] { LabeledContent("AutoMod Rule", value: rule) }
            }
            Section("Reason") {
                Text(entry.reason ?? "No reason given").foregroundStyle(entry.reason == nil ? .secondary : .primary)
            }
            if !entry.changes.isEmpty {
                Section("Changes") { ForEach(entry.changes, id: \.self) { change($0) } }
            }
            Section { LabeledContent("Entry ID", value: entry.id.description).textSelection(.enabled) }
        }
        .navigationTitle(kind.title)
    }

    private func change(_ change: ServerAuditLogEntry.Change) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title(change.key)).font(.subheadline.weight(.semibold))
            if ["permissions", "allow", "deny"].contains(change.key) {
                let old = UInt64(change.oldValue ?? "") ?? 0, new = UInt64(change.newValue ?? "") ?? 0
                permissions("Added", new & ~old)
                permissions("Removed", old & ~new)
            } else {
                if let old = change.oldValue { LabeledContent("Before", value: text(old, key: change.key)) }
                if let new = change.newValue { LabeledContent("After", value: text(new, key: change.key)) }
            }
        }
        .font(.subheadline)
    }

    @ViewBuilder private func permissions(_ label: String, _ bits: UInt64) -> some View {
        if bits != 0 { LabeledContent(label, value: PadServerPermission.names(in: bits)) }
    }

    private func title(_ key: String) -> String {
        switch key {
        case "$add": "Roles Added"
        case "$remove": "Roles Removed"
        case "nick": "Nickname"
        case "communication_disabled_until": "Timed Out Until"
        case "rate_limit_per_user": "Slow Mode"
        case "nsfw": "Age-Restricted"
        default: key.replacing("_id", with: "").replacing("_", with: " ").capitalized
        }
    }

    private func text(_ value: String, key: String) -> String {
        switch key {
        case "color": "#" + String(format: "%06X", Int(value) ?? 0)
        case "rate_limit_per_user": padDuration(Int(value) ?? 0)
        case "communication_disabled_until":
            (try? Date(value, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)))?
                .formatted(date: .abbreviated, time: .shortened) ?? value
        default: session.auditName(value) ?? value
        }
    }
}
