import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

struct PadServerChannelsPage: View {
    let session: PadServerAdmin

    var body: some View {
        PadServerAdminForm {
            group(nil)
            ForEach(session.categories) { group($0) }
            if session.categories.count > 1 {
                Section("Category Order") {
                    ForEach(session.categories) { category in
                        Text(category.name)
                    }
                    .onMove { move(session.categories, from: $0, to: $1) }
                }
            }
        }
        .navigationTitle("Channels")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) { NavigationLink(value: PadServerAdminRoute.newChannel) { Label("New Channel", systemImage: "plus") } }
        }
        .task(id: session.revision) { await session.loadCategories() }
    }

    @ViewBuilder private func group(_ category: Channel?) -> some View {
        let channels = session.model.visibleChannels.filter { $0.categoryID == category?.id }
            // Discord always lists voice channels after the others.
            .sorted { ($0.kind == .voice ? 1 : 0, $0.position, $0.id) < ($1.kind == .voice ? 1 : 0, $1.position, $1.id) }
        if category != nil || !channels.isEmpty {
            Section {
                ForEach(channels) { channel in
                    NavigationLink(value: PadServerAdminRoute.channel(channel.id)) {
                        HStack {
                            Label(channel.name, systemImage: channel.kind.padSymbol)
                            Spacer()
                            if channel.rateLimitPerUser > 0 {
                                Image(systemName: "tortoise.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Slow mode on")
                            }
                        }
                    }
                }
                .onMove { move(channels, from: $0, to: $1) }
                if let category {
                    NavigationLink("Edit Category", value: PadServerAdminRoute.channel(category.id)).foregroundStyle(.secondary)
                }
            } header: {
                Text(category?.name ?? "No Category")
            }
        }
    }

    private func move(_ channels: [Channel], from source: IndexSet, to destination: Int) {
        var moved = channels
        moved.move(fromOffsets: source, toOffset: destination)
        // Order only matters among these, so they are numbered again from where they already start.
        let start = channels.map(\.position).min() ?? 0
        let positions = moved.enumerated().reduce(into: [ChannelID: Int]()) { changed, item in
            if item.element.position != start + item.offset { changed[item.element.id] = start + item.offset }
        }
        if !positions.isEmpty { session.perform(.moveChannels(positions), done: "Order saved") }
    }
}

private extension ChannelKindValue {
    var padSymbol: String {
        switch self {
        case .voice: "speaker.wave.2.fill"
        case .announcement: "megaphone.fill"
        case .forum: "bubble.left.and.bubble.right.fill"
        default: "number"
        }
    }
}

struct PadServerNewChannelPage: View {
    let session: PadServerAdmin
    @State private var name = ""
    @State private var type = ServerChannelType.text
    @State private var parent: ChannelID?

    private var types: [ServerChannelType] {
        let isCommunity = session.guild?.features.contains(ServerFeature.community.rawValue) == true
        return ServerChannelType.allCases.filter { isCommunity || ![.announcement, .forum].contains($0) }
    }

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        PadServerAdminForm {
            Section {
                Picker("Type", selection: $type) { ForEach(types, id: \.self) { Text($0.title).tag($0) } }
                TextField("Name", text: $name)
                if type != .category {
                    Picker("Category", selection: $parent) {
                        Text("None").tag(ChannelID?.none)
                        ForEach(session.categories) { Text($0.name).tag(ChannelID?.some($0.id)) }
                    }
                }
            } footer: {
                Text("A channel in a category starts with that category’s permissions.")
            }
            Section {
                Button("Create") {
                    let session = session
                    session.perform(
                        .createChannel(name: trimmed, type: type, parentID: type == .category ? nil : parent), done: "\(type.title) created"
                    ) { session.path.removeLast() }
                }
                .disabled(!(1 ... 100).contains(trimmed.utf16.count))
            }
        }
        .navigationTitle("New Channel")
    }
}

private extension ServerChannelType {
    var title: String {
        switch self {
        case .text: "Text Channel"
        case .voice: "Voice Channel"
        case .category: "Category"
        case .announcement: "Announcement Channel"
        case .forum: "Forum"
        }
    }
}

struct PadServerChannelPage: View {
    let session: PadServerAdmin
    let channelID: ChannelID

    var body: some View {
        if let channel = session.channel(channelID) {
            PadServerChannelForm(session: session, channel: channel, isCategory: session.categories.contains { $0.id == channelID })
        } else {
            ContentUnavailableView("Channel Deleted", systemImage: "number", description: Text("This channel no longer exists, or you can’t see it."))
        }
    }
}

private struct PadServerChannelForm: View {
    private static let delays = [0, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 21600]

    let session: PadServerAdmin
    let channel: Channel
    let isCategory: Bool
    @State private var edit = ServerChannelEdit()
    @State private var confirmsDeletion = false

    private var overwrites: [ChannelPermissionOverwrite] { channel.permissionOverwrites ?? [] }
    private var everyone: ChannelPermissionOverwrite {
        overwrites.first { $0.id == session.guildID.description } ?? ChannelPermissionOverwrite(id: session.guildID.description, type: 0)
    }

    private var isValid: Bool {
        (1 ... 100).contains((edit.name ?? channel.name).trimmingCharacters(in: .whitespaces).utf16.count) && (edit.topic ?? "").utf16.count <= 1024
    }

    var body: some View {
        PadServerAdminForm {
            Section("Overview") {
                TextField("Name", text: Binding(get: { edit.name ?? channel.name }, set: { edit.name = $0 == channel.name ? nil : $0 }))
                if channel.kind == .text || channel.kind == .announcement {
                    TextField("Topic", text: Binding(
                        get: { edit.topic ?? channel.topic ?? "" }, set: { edit.topic = $0 == channel.topic ?? "" ? nil : $0 }
                    ), axis: .vertical)
                }
            }
            if !isCategory { limits }
            if session.can(DiscordPermissionBits.manageRoles) { permissions }
            Section { Button(isCategory ? "Delete Category" : "Delete Channel", role: .destructive) { confirmsDeletion = true } }
        }
        .navigationTitle(channel.name)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var edit = edit
                    edit.name = edit.name?.trimmingCharacters(in: .whitespaces)
                    session.perform(.updateChannel(channel.id, edit), done: "Saved") { self.edit = ServerChannelEdit() }
                }
                .disabled(edit == ServerChannelEdit() || !isValid)
            }
        }
        .confirmationDialog("Delete \(channel.name)?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let session = session
                session.perform(.deleteChannel(channel.id), done: "\(channel.name) deleted") { session.path.removeLast() }
            }
        } message: {
            Text(isCategory ? "Its channels stay, outside any category." : "Its messages are deleted for everyone. This can’t be undone.")
        }
    }

    private var limits: some View {
        Section {
            Picker("Slow Mode", selection: Binding(
                get: { edit.slowmodeSeconds ?? channel.rateLimitPerUser }, set: { edit.slowmodeSeconds = $0 == channel.rateLimitPerUser ? nil : $0 }
            )) {
                ForEach(Set(Self.delays + [channel.rateLimitPerUser]).sorted(), id: \.self) { Text($0 == 0 ? "Off" : padDuration($0)).tag($0) }
            }
            Toggle("Age-Restricted", isOn: Binding(
                get: { edit.isAgeRestricted ?? channel.isAgeRestricted }, set: { edit.isAgeRestricted = $0 == channel.isAgeRestricted ? nil : $0 }
            ))
        } header: {
            Text("Limits")
        } footer: {
            Text("Slow mode sets how long each person waits between messages.")
        }
    }

    @ViewBuilder private var permissions: some View {
        let view = DiscordPermissionBits.viewChannel
        Section {
            Toggle("Private", isOn: session.binding(everyone.deny & view != 0) { isPrivate in
                var overwrite = everyone
                overwrite.allow &= ~view
                overwrite.deny = isPrivate ? overwrite.deny | view : overwrite.deny & ~view
                return .setOverwrite(channel.id, overwrite)
            })
            principal(everyone.id, title: "Everyone")
            ForEach(overwrites.filter { $0.id != everyone.id }, id: \.id) { principal($0.id, title: name($0)) }
            let added = Set(overwrites.map(\.id))
            Menu("Add Role", systemImage: "plus") {
                ForEach(session.assignableRoles.filter { !added.contains($0.id.description) }) { role in
                    Button(role.name) { session.path.append(.channelPermissions(channel.id, principal: role.id.description)) }
                }
            }
        } header: {
            Text("Permissions")
        } footer: {
            Text("A private \(isCategory ? "category" : "channel") is visible only to administrators and the roles and people allowed here.")
        }
    }

    private func principal(_ id: String, title: String) -> some View {
        NavigationLink(title, value: PadServerAdminRoute.channelPermissions(channel.id, principal: id))
    }

    private func name(_ overwrite: ChannelPermissionOverwrite) -> String {
        session.auditName(overwrite.id) ?? (overwrite.type == 0 ? "Unknown role" : "Member \(overwrite.id)")
    }
}

/// One role's or member's permissions in one channel, each allowed, denied or left to their roles.
struct PadServerChannelPermissionsPage: View {
    private enum Choice: Hashable { case deny, inherit, allow }

    let session: PadServerAdmin
    let channelID: ChannelID
    let principal: String
    @State private var draft: ChannelPermissionOverwrite?

    private var saved: ChannelPermissionOverwrite? { session.channel(channelID)?.permissionOverwrites?.first { $0.id == principal } }
    private var current: ChannelPermissionOverwrite { draft ?? saved ?? ChannelPermissionOverwrite(id: principal, type: 0) }

    var body: some View {
        PadServerAdminForm {
            ForEach(PadServerPermission.groups.filter { !$0.isServerWide }, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.permissions) { permission in
                        LabeledContent(permission.title) {
                            Picker(permission.title, selection: choice(permission.id)) {
                                Image(systemName: "xmark").accessibilityLabel("Deny").tag(Choice.deny)
                                Image(systemName: "minus").accessibilityLabel("Use Role Setting").tag(Choice.inherit)
                                Image(systemName: "checkmark").accessibilityLabel("Allow").tag(Choice.allow)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 132)
                        }
                        .disabled(!session.can(permission.id))
                    }
                }
            }
            if saved != nil {
                Section {
                    Button("Clear All", role: .destructive) {
                        let session = session
                        session.perform(.deleteOverwrite(channelID, id: principal), done: "Permissions cleared") { session.path.removeLast() }
                    }
                } footer: {
                    Text("Goes back to what their roles and the server allow.")
                }
            }
        }
        .navigationTitle(principal == session.guildID.description ? "Everyone" : session.auditName(principal) ?? "Permissions")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let session = session
                    session.perform(.setOverwrite(channelID, current), done: "Permissions saved") { session.path.removeLast() }
                }
                .disabled(draft == nil || draft == saved)
            }
        }
    }

    private func choice(_ bit: UInt64) -> Binding<Choice> {
        Binding(get: { current.allow & bit != 0 ? .allow : current.deny & bit != 0 ? .deny : .inherit }, set: { choice in
            var next = current
            next.allow = choice == .allow ? next.allow | bit : next.allow & ~bit
            next.deny = choice == .deny ? next.deny | bit : next.deny & ~bit
            draft = next
        })
    }
}
