import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

struct PadServerModerationPage: View {
    let session: PadServerAdmin

    var body: some View {
        PadServerAdminForm {
            PadServerAdminTiles {
                PadServerAdminLink("Members", symbol: "person.2.fill", tint: .green, to: .members, in: session, isTile: true)
                PadServerAdminLink("Timeouts", symbol: "clock.fill", tint: .orange, to: .timeouts, in: session, isTile: true)
                PadServerAdminLink("Bans", symbol: "nosign", tint: .red, to: .bans, in: session, isTile: true)
                PadServerAdminLink("Audit Log", symbol: "list.bullet.clipboard.fill", tint: .teal, to: .auditLog(nil), in: session, isTile: true)
            }
            Section {
                PadServerAdminLink("AutoMod & Safety", symbol: "shield.lefthalf.filled", tint: .indigo, to: .safety, in: session)
                PadServerAdminLink("Channels & Slow Mode", symbol: "number", tint: .blue, to: .channels, in: session)
            } footer: {
                Text("To delete a message, touch and hold it in its channel.")
            }
            if session.can(DiscordPermissionBits.viewAuditLog) {
                PadServerAuditPreview(session: session, target: nil, title: "Recent Moderation")
            }
        }
        .navigationTitle("Moderation")
    }
}

// MARK: Members

struct PadServerMemberRow: View {
    let session: PadServerAdmin
    let member: Member

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: member.user.displayName, url: member.guildAvatarURL ?? member.user.avatarURL, size: 40)
                .overlay(alignment: .bottomTrailing) { PresenceIndicator(status: member.status, size: 12) }
            VStack(alignment: .leading, spacing: 2) {
                Text(member.user.displayName).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if member.isTimedOut {
                Image(systemName: "clock.fill").foregroundStyle(.orange).accessibilityLabel("Timed out")
            }
        }
    }

    private var detail: String {
        (["@\(member.user.username)"] + session.roles(of: member).prefix(2).map(\.name)).joined(separator: " · ")
    }
}

extension Member {
    var isTimedOut: Bool { communicationDisabledUntil.map { $0 > .now } ?? false }
}

struct PadServerMembersPage: View {
    let session: PadServerAdmin
    let destination: (UserID) -> PadServerAdminRoute
    @State private var query = ""
    @State private var isSearching = false
    @State private var error: String?

    private var shown: [Member] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return session.allMembers }
        return session.allMembers.filter {
            $0.user.displayName.localizedCaseInsensitiveContains(query) || $0.user.username.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        PadServerAdminForm {
            Section {
                ForEach(shown) { member in
                    NavigationLink(value: destination(member.id)) { PadServerMemberRow(session: session, member: member) }
                }
                if isSearching {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if shown.isEmpty {
                    Text("No members found").foregroundStyle(.secondary)
                }
            } footer: {
                if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text("This is the part of the member list loaded so far. Search to find anyone else in the server.")
                }
            }
        }
        .navigationTitle("Members")
        .searchable(text: $query, prompt: "Name or username")
        .task(id: query) { await search() }
    }

    private func search() async {
        error = nil
        isSearching = false
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(350))
            isSearching = true
            session.remember(try await session.provider.searchMembers(in: session.guildID, query: query, limit: 100))
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
        isSearching = false
    }
}

struct PadServerMemberPage: View {
    let session: PadServerAdmin
    let userID: UserID

    var body: some View {
        if let member = session.member(userID) {
            PadServerAdminForm {
                header(member)
                details(member)
                actions(member)
                if session.can(DiscordPermissionBits.viewAuditLog) {
                    PadServerAuditPreview(session: session, target: userID, title: "Moderation History")
                }
            }
            .navigationTitle(member.user.displayName)
        } else {
            ContentUnavailableView("Member Not Found", systemImage: "person.slash", description: Text("They may have left the server."))
        }
    }

    private func header(_ member: Member) -> some View {
        Section {
            VStack(spacing: 8) {
                AvatarView(name: member.user.displayName, url: member.guildAvatarURL ?? member.user.avatarURL, size: 80)
                    .overlay(alignment: .bottomTrailing) { PresenceIndicator(status: member.status, size: 20) }
                Text(member.user.displayName).font(.title3.bold())
                Text("@\(member.user.username)").foregroundStyle(.secondary)
                Button("View Profile") {
                    let model = session.model
                    PadServerAdminPresentation.shared.close { model.padShowProfile(member.user) }
                }
                .buttonStyle(.glass)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    private func details(_ member: Member) -> some View {
        Section {
            if let joined = member.joinedAt { LabeledContent("Joined Server", value: joined.formatted(date: .abbreviated, time: .omitted)) }
            LabeledContent("Joined Discord", value: userID.createdAt.formatted(date: .abbreviated, time: .omitted))
            if session.can(DiscordPermissionBits.manageRoles) {
                NavigationLink(value: PadServerAdminRoute.memberRoles(userID)) { roles(member) }
            } else {
                roles(member)
            }
        }
    }

    private func roles(_ member: Member) -> some View {
        LabeledContent("Roles") {
            let names = session.roles(of: member).map(\.name)
            Text(names.isEmpty ? "None" : names.formatted(.list(type: .and)))
        }
    }

    @ViewBuilder private func actions(_ member: Member) -> some View {
        let canTimeOut = session.can(DiscordPermissionBits.moderateMembers, to: member)
        let canKick = session.can(DiscordPermissionBits.kickMembers, to: member)
        let canBan = session.can(DiscordPermissionBits.banMembers, to: member)
        if canTimeOut || canKick || canBan {
            Section("Actions") {
                if canTimeOut {
                    if member.isTimedOut, let end = member.communicationDisabledUntil {
                        LabeledContent("Timed Out Until", value: end.formatted(date: .abbreviated, time: .shortened))
                        Button("End Timeout Now", systemImage: "clock.arrow.circlepath") {
                            session.perform(.timeout(userID, until: nil), done: "Timeout ended")
                        }
                    }
                    NavigationLink(value: PadServerAdminRoute.memberAction(.timeout, userID)) {
                        Label(member.isTimedOut ? "Change Timeout" : "Time Out", systemImage: "clock")
                    }
                }
                if canKick {
                    NavigationLink(value: PadServerAdminRoute.memberAction(.kick, userID)) {
                        Label("Kick", systemImage: "door.left.hand.open").foregroundStyle(.red)
                    }
                }
                if canBan {
                    NavigationLink(value: PadServerAdminRoute.memberAction(.ban, userID)) {
                        Label("Ban", systemImage: "nosign").foregroundStyle(.red)
                    }
                }
            }
        }
    }
}

/// Explains one action, takes its options and reason, and sends it only from its own labelled button.
struct PadServerMemberActionPage: View {
    private enum Length: Hashable { case seconds(Int), custom }

    private static let lengths = [60, 300, 600, 3600, 86400, 604_800]
    private static let deletions = [0, 3600, 21600, 43200, 86400, 259_200, 604_800]
    /// Discord's longest timeout, less a minute so a slow request still lands inside it.
    private static let longest: TimeInterval = 28 * 86400 - 60

    let session: PadServerAdmin
    let action: PadServerAdminRoute.MemberAction
    let userID: UserID
    @State private var reason = ""
    @State private var length = Length.seconds(600)
    @State private var end = Date.now.addingTimeInterval(86400)
    @State private var deletion = 0

    private var name: String { session.user(userID)?.displayName ?? "this member" }

    var body: some View {
        if let member = session.member(userID), session.can(permission, to: member) {
            form
        } else {
            ContentUnavailableView(
                "Can’t Do This", systemImage: "lock", description: Text("Their highest role isn’t below yours, or they’ve left the server.")
            )
        }
    }

    private var form: some View {
        PadServerAdminForm {
            if action == .timeout {
                Section {
                    Picker("Length", selection: $length) {
                        ForEach(Self.lengths, id: \.self) { Text(padDuration($0)).tag(Length.seconds($0)) }
                        Text("Until a Date").tag(Length.custom)
                    }
                    if length == .custom {
                        DatePicker("Ends", selection: $end, in: Date.now.addingTimeInterval(60) ... Date.now.addingTimeInterval(Self.longest))
                    }
                } footer: {
                    Text("They can’t send messages, react or join voice until it ends. Discord ends it on its own.")
                }
            }
            if action == .ban {
                Section {
                    Picker("Delete Messages", selection: $deletion) {
                        ForEach(Self.deletions, id: \.self) { Text($0 == 0 ? "None" : "Last \(padDuration($0))").tag($0) }
                    }
                } footer: {
                    Text("They’re removed and can’t rejoin until someone unbans them. Deleted messages can’t be restored.")
                }
            }
            Section {
                TextField("Reason (optional)", text: $reason, axis: .vertical)
            } footer: {
                Text("Saved in the server’s audit log. \(name) isn’t told.")
            }
            Section {
                Button(role: action == .timeout ? nil : .destructive, action: send) {
                    Text(title).fontWeight(.semibold).frame(maxWidth: .infinity)
                }
            } footer: {
                if action == .kick { Text("They can rejoin with a new invite.") }
            }
        }
        .navigationTitle(title)
    }

    private var permission: UInt64 {
        switch action {
        case .timeout: DiscordPermissionBits.moderateMembers
        case .kick: DiscordPermissionBits.kickMembers
        case .ban: DiscordPermissionBits.banMembers
        }
    }

    private var title: String {
        switch action {
        case .timeout: "Time Out \(name)"
        case .kick: "Kick \(name)"
        case .ban: "Ban \(name)"
        }
    }

    private func send() {
        let session = session
        switch action {
        case .timeout:
            let until = if case let .seconds(seconds) = length { Date.now.addingTimeInterval(TimeInterval(seconds)) } else { end }
            session.perform(.timeout(userID, until: until), reason: reason, done: "\(name) timed out") { session.path.removeLast() }
        // The member's own page has nothing left to show either.
        case .kick:
            session.perform(.kick(userID), reason: reason, done: "\(name) kicked") { session.path.removeLast(2) }
        case .ban:
            session.perform(.ban(userID, deleteMessageSeconds: deletion), reason: reason, done: "\(name) banned") { session.path.removeLast(2) }
        }
    }
}

func padDuration(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.weeks, .days, .hours, .minutes, .seconds], width: .wide))
}

struct PadServerMemberRolesPage: View {
    let session: PadServerAdmin
    let userID: UserID

    var body: some View {
        let held = Set(session.member(userID).map(session.roleIDs) ?? [])
        PadServerAdminForm {
            Section {
                ForEach(session.assignableRoles) { role in
                    Toggle(isOn: session.binding(held.contains(role.id), done: "Roles updated") { .setRole(role.id, userID, isAssigned: $0) }) {
                        PadServerRoleLabel(role: role)
                    }
                    .disabled(!session.canManage(role))
                }
            } footer: {
                Text("You can give and take only roles below your own highest one.")
            }
        }
        .navigationTitle("Roles")
    }
}

// MARK: Timeouts and bans

struct PadServerTimeoutsPage: View {
    let session: PadServerAdmin

    var body: some View {
        let timedOut = session.allMembers.filter(\.isTimedOut)
        PadServerAdminForm {
            Section {
                ForEach(timedOut) { member in
                    NavigationLink(value: PadServerAdminRoute.member(member.id)) {
                        VStack(alignment: .leading, spacing: 6) {
                            PadServerMemberRow(session: session, member: member)
                            if let end = member.communicationDisabledUntil {
                                Text("Ends \(end, format: .relative(presentation: .named))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if timedOut.isEmpty { Text("No active timeouts among loaded members").foregroundStyle(.secondary) }
            } footer: {
                Text("Discord has no list of timeouts, so this covers only members loaded so far. The audit log has every timeout given.")
            }
            Section { PadServerAdminLink("Find a Member", symbol: "magnifyingglass", tint: .blue, to: .members, in: session) }
        }
        .navigationTitle("Timeouts")
    }
}

struct PadServerBansPage: View {
    private static let pageSize = 1000

    let session: PadServerAdmin
    @State private var query = ""
    @State private var older: [ServerBan] = []
    @State private var isLoadingMore = false
    @State private var unbanning: ServerBan?

    var body: some View {
        PadServerAdminLoad(session: session, load: { [guildID = session.guildID] in try await $0.serverBans(in: guildID, after: nil) }) { first in
            let bans = first + older
            let shown = query.isEmpty ? bans : bans.filter {
                $0.user.displayName.localizedCaseInsensitiveContains(query) || $0.user.username.localizedCaseInsensitiveContains(query)
            }
            PadServerAdminForm {
                Section {
                    ForEach(shown) { row($0) }
                    if shown.isEmpty { Text(query.isEmpty ? "No one is banned" : "No matches").foregroundStyle(.secondary) }
                }
                if let last = bans.last, bans.count.isMultiple(of: Self.pageSize) {
                    Section { Button("Load More") { loadMore(after: last.id) }.disabled(isLoadingMore) }
                }
            }
            // The first page is read again after each change, and what followed it no longer lines up.
            .onChange(of: session.revision) { older = [] }
        }
        .navigationTitle("Bans")
        .searchable(text: $query)
        .confirmationDialog(
            "Unban \(unbanning?.user.displayName ?? "")?",
            isPresented: Binding(get: { unbanning != nil }, set: { if !$0 { unbanning = nil } }), titleVisibility: .visible, presenting: unbanning
        ) { ban in
            Button("Unban") { session.perform(.unban(ban.id), done: "\(ban.user.displayName) unbanned") }
        } message: { _ in
            Text("They can rejoin with an invite.")
        }
    }

    private func row(_ ban: ServerBan) -> some View {
        HStack(spacing: 12) {
            AvatarView(name: ban.user.displayName, url: ban.user.avatarURL, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(ban.user.displayName)
                Text(ban.reason ?? "No reason given").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Unban") { unbanning = ban }.buttonStyle(.glass).controlSize(.small)
        }
    }

    private func loadMore(after id: UserID) {
        isLoadingMore = true
        Task {
            defer { isLoadingMore = false }
            do {
                older += try await session.provider.serverBans(in: session.guildID, after: id)
            } catch {
                session.failure = error.localizedDescription
            }
        }
    }
}
