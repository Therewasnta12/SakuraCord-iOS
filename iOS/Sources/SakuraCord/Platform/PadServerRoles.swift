import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// Discord's permissions, by the names its own settings use.
struct PadServerPermission: Hashable, Identifiable {
    let id: UInt64
    let title: String
    var isDangerous = false

    /// `isServerWide` marks the groups a single channel can't override.
    static let groups: [(title: String, isServerWide: Bool, permissions: [PadServerPermission])] = [
        ("Advanced", true, [.init(id: DiscordPermissionBits.administrator, title: "Administrator", isDangerous: true)]),
        ("Server", true, [
            .init(id: DiscordPermissionBits.manageGuild, title: "Manage Server", isDangerous: true),
            .init(id: DiscordPermissionBits.viewAuditLog, title: "View Audit Log"),
            .init(id: 1 << 19, title: "View Server Insights"),
            .init(id: 1 << 43, title: "Create Emoji, Stickers & Sounds"),
            .init(id: 1 << 30, title: "Manage Emoji, Stickers & Sounds")
        ]),
        ("Members", true, [
            .init(id: DiscordPermissionBits.kickMembers, title: "Kick Members", isDangerous: true),
            .init(id: DiscordPermissionBits.banMembers, title: "Ban Members", isDangerous: true),
            .init(id: DiscordPermissionBits.moderateMembers, title: "Time Out Members", isDangerous: true),
            .init(id: DiscordPermissionBits.changeNickname, title: "Change Own Nickname"),
            .init(id: DiscordPermissionBits.manageNicknames, title: "Manage Nicknames")
        ]),
        ("General", false, [
            .init(id: DiscordPermissionBits.viewChannel, title: "View Channels"),
            .init(id: DiscordPermissionBits.manageChannels, title: "Manage Channels", isDangerous: true),
            .init(id: DiscordPermissionBits.manageRoles, title: "Manage Roles & Permissions", isDangerous: true),
            .init(id: DiscordPermissionBits.manageWebhooks, title: "Manage Webhooks", isDangerous: true),
            .init(id: DiscordPermissionBits.createInstantInvite, title: "Create Invites")
        ]),
        ("Text", false, [
            .init(id: DiscordPermissionBits.sendMessages, title: "Send Messages"),
            .init(id: DiscordPermissionBits.sendMessagesInThreads, title: "Send Messages in Threads"),
            .init(id: DiscordPermissionBits.createPublicThreads, title: "Create Public Threads"),
            .init(id: DiscordPermissionBits.createPrivateThreads, title: "Create Private Threads"),
            .init(id: DiscordPermissionBits.embedLinks, title: "Embed Links"),
            .init(id: DiscordPermissionBits.attachFiles, title: "Attach Files"),
            .init(id: DiscordPermissionBits.addReactions, title: "Add Reactions"),
            .init(id: DiscordPermissionBits.useExternalEmojis, title: "Use External Emoji"),
            .init(id: DiscordPermissionBits.useExternalStickers, title: "Use External Stickers"),
            .init(id: DiscordPermissionBits.mentionEveryone, title: "Mention @everyone & All Roles", isDangerous: true),
            .init(id: DiscordPermissionBits.manageMessages, title: "Delete Others’ Messages", isDangerous: true),
            .init(id: DiscordPermissionBits.pinMessages, title: "Pin Messages"),
            .init(id: DiscordPermissionBits.bypassSlowmode, title: "Bypass Slow Mode"),
            .init(id: DiscordPermissionBits.manageThreads, title: "Manage Threads"),
            .init(id: DiscordPermissionBits.readMessageHistory, title: "Read Message History"),
            .init(id: 1 << 12, title: "Send Text-to-Speech"),
            .init(id: DiscordPermissionBits.sendVoiceMessages, title: "Send Voice Messages"),
            .init(id: 1 << 49, title: "Create Polls")
        ]),
        ("Voice", false, [
            .init(id: DiscordPermissionBits.connect, title: "Connect"),
            .init(id: DiscordPermissionBits.speak, title: "Speak"),
            .init(id: 1 << 9, title: "Video & Screen Share"),
            .init(id: DiscordPermissionBits.useSoundboard, title: "Use Soundboard"),
            .init(id: DiscordPermissionBits.useExternalSounds, title: "Use External Sounds"),
            .init(id: 1 << 25, title: "Use Voice Activity"),
            .init(id: 1 << 8, title: "Priority Speaker"),
            .init(id: DiscordPermissionBits.muteMembers, title: "Mute Members"),
            .init(id: 1 << 23, title: "Deafen Members"),
            .init(id: DiscordPermissionBits.moveMembers, title: "Move Members"),
            .init(id: 1 << 48, title: "Set Voice Channel Status"),
            .init(id: 1 << 32, title: "Request to Speak on Stage")
        ]),
        ("Apps & Events", false, [
            .init(id: 1 << 31, title: "Use App Commands"),
            .init(id: 1 << 39, title: "Use Activities"),
            .init(id: 1 << 50, title: "Use External Apps"),
            .init(id: 1 << 44, title: "Create Events"),
            .init(id: 1 << 33, title: "Manage Events")
        ])
    ]

    static func names(in bits: UInt64) -> String {
        let names = groups.flatMap(\.permissions).filter { bits & $0.id != 0 }.map(\.title)
        return names.isEmpty ? "Other permissions" : names.formatted(.list(type: .and))
    }
}

enum PadServerOrder {
    /// The new positions after dragging within `ordered`, highest role first. Only roles from `firstMovable` on move,
    /// so a role can't be lifted level with or above the person moving it.
    static func positions(of ordered: [GuildRole], moving source: IndexSet, to destination: Int, firstMovable: Int) -> [RoleID: Int] {
        guard source.allSatisfy({ $0 >= firstMovable }) else { return [:] }
        var moved = ordered
        moved.move(fromOffsets: source, toOffset: max(destination, firstMovable))
        // @everyone holds position 0 beneath these.
        return moved.enumerated().dropFirst(firstMovable).reduce(into: [:]) { changed, item in
            let position = moved.count - item.offset
            if item.element.position != position { changed[item.element.id] = position }
        }
    }
}

struct PadServerRoleLabel: View {
    let role: GuildRole

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(role.colorHex.flatMap { $0 == 0 ? nil : Color(hex: $0) } ?? .secondary)
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            Text(role.name)
        }
    }
}

struct PadServerRolesPage: View {
    let session: PadServerAdmin
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        let roles = session.assignableRoles
        PadServerAdminForm {
            Section {
                ForEach(roles) { role in
                    NavigationLink(value: PadServerAdminRoute.role(role.id)) {
                        HStack {
                            PadServerRoleLabel(role: role)
                            Spacer()
                            if !session.canManage(role) {
                                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Can’t be changed by you")
                            }
                        }
                    }
                    .moveDisabled(!session.canManage(role))
                }
                .onMove { source, destination in
                    let firstMovable = roles.firstIndex(where: session.canManage) ?? roles.count
                    let positions = PadServerOrder.positions(of: roles, moving: source, to: destination, firstMovable: firstMovable)
                    if !positions.isEmpty { session.perform(.moveRoles(positions), done: "Roles reordered") }
                }
            } header: {
                Text("Highest First")
            } footer: {
                Text("People can manage only members and roles below their own highest role. Tap Edit to reorder.")
            }
            if let everyone = session.roles.first(where: session.isEveryone) {
                Section {
                    NavigationLink("Default Permissions", value: PadServerAdminRoute.role(everyone.id))
                } footer: {
                    Text("What every member can do, whatever their roles.")
                }
            }
        }
        .navigationTitle("Roles & Permissions")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) { Button("New Role", systemImage: "plus") { name = ""; isNaming = true } }
        }
        .alert("New Role", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create") { session.perform(.createRole(ServerRoleEdit(name: name.trimmingCharacters(in: .whitespaces))), done: "Role created") }
                .disabled(!(1 ... 100).contains(name.trimmingCharacters(in: .whitespaces).utf16.count))
        } message: {
            Text("It starts with no extra permissions.")
        }
    }
}

struct PadServerRolePage: View {
    let session: PadServerAdmin
    let roleID: RoleID

    var body: some View {
        if let role = session.roles.first(where: { $0.id == roleID }) {
            PadServerRoleForm(session: session, role: role)
        } else {
            ContentUnavailableView("Role Deleted", systemImage: "person.badge.key", description: Text("This role no longer exists."))
        }
    }
}

private struct PadServerRoleForm: View {
    let session: PadServerAdmin
    let role: GuildRole
    @State private var edit = ServerRoleEdit()
    @State private var confirmsDeletion = false

    private var isEveryone: Bool { session.isEveryone(role) }
    private var isEditable: Bool { session.canManage(role) }
    private var permissions: UInt64 { edit.permissions(applyingTo: role.permissions ?? 0) }
    private var name: String { edit.name ?? role.name }
    private var color: UInt32 { edit.colorHex ?? role.colorHex ?? 0 }

    var body: some View {
        PadServerAdminForm {
            if !isEditable {
                Section { Label("This role isn’t below your highest one, so you can only view it.", systemImage: "lock") }
            }
            if !isEveryone { display.disabled(!isEditable) }
            ForEach(PadServerPermission.groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.permissions) { permission in
                        Toggle(isOn: granting(permission.id)) {
                            HStack {
                                Text(permission.title)
                                if permission.isDangerous {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption).foregroundStyle(.orange).accessibilityLabel("Powerful permission")
                                }
                            }
                        }
                        // Discord lets nobody hand out a permission they don't have.
                        .disabled(!isEditable || !session.can(permission.id))
                    }
                }
            }
            if !isEveryone, isEditable {
                Section { Button("Delete Role", role: .destructive) { confirmsDeletion = true } }
            }
        }
        .navigationTitle(isEveryone ? "Default Permissions" : role.name)
        .toolbar {
            if isEditable {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(edit == ServerRoleEdit() || !(1 ... 100).contains(name.trimmingCharacters(in: .whitespaces).utf16.count))
                }
            }
        }
        .confirmationDialog("Delete \(role.name)?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
            Button("Delete Role", role: .destructive) {
                let session = session
                session.perform(.deleteRole(role.id), done: "Role deleted") { session.path.removeLast() }
            }
        } message: {
            Text("Everyone who has it loses its permissions.")
        }
    }

    @ViewBuilder private var display: some View {
        Section("Display") {
            TextField("Name", text: Binding(get: { name }, set: { edit.name = $0 == role.name ? nil : $0 }))
            Toggle("Custom Color", isOn: Binding(get: { color != 0 }, set: { setColor($0 ? 0x5865F2 : 0) }))
            if color != 0 {
                ColorPicker("Color", selection: Binding(get: { Color(hex: color) }, set: { setColor($0.padHex) }), supportsOpacity: false)
            }
            Toggle("Anyone Can Mention", isOn: Binding(
                get: { edit.isMentionable ?? role.isMentionable }, set: { edit.isMentionable = $0 == role.isMentionable ? nil : $0 }
            ))
        }
    }

    private func setColor(_ hex: UInt32) { edit.colorHex = hex == role.colorHex ?? 0 ? nil : hex }

    private func granting(_ bit: UInt64) -> Binding<Bool> {
        Binding(get: { permissions & bit != 0 }, set: { isOn in
            edit.granted &= ~bit
            edit.revoked &= ~bit
            guard isOn != ((role.permissions ?? 0) & bit != 0) else { return }
            if isOn { edit.granted |= bit } else { edit.revoked |= bit }
        })
    }

    private func save() {
        var edit = edit
        edit.name = edit.name?.trimmingCharacters(in: .whitespaces)
        session.perform(.updateRole(role.id, edit), done: "Role saved") { self.edit = ServerRoleEdit() }
    }
}

private extension Color {
    var padHex: UInt32 {
        let color = resolve(in: EnvironmentValues())
        func byte(_ value: Float) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        // Discord reads 0 as "no colour", so black becomes the nearest shade it keeps.
        return max(1, byte(color.red) << 16 | byte(color.green) << 8 | byte(color.blue))
    }
}
