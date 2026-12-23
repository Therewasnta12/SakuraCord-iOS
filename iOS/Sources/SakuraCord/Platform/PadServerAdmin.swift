import DiscordProtocol
import Observation
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// One visit to a server's moderation or settings, kept outside the sheet so it survives the sheet hiding for a security check.
@Observable
final class PadServerAdmin {
    enum Kind {
        case moderation, settings

        private var permissions: [UInt64] {
            switch self {
            case .moderation: [
                DiscordPermissionBits.kickMembers, DiscordPermissionBits.banMembers,
                DiscordPermissionBits.moderateMembers, DiscordPermissionBits.viewAuditLog
            ]
            case .settings: [
                DiscordPermissionBits.manageGuild, DiscordPermissionBits.manageRoles, DiscordPermissionBits.manageChannels
            ]
            }
        }

        /// Whether the account can use anything this opens.
        func isAvailable(in guildID: GuildID, model: AppModel) -> Bool {
            _ = model.guildRoles
            guard let access = model.memberManagementContext(in: guildID) else { return false }
            return permissions.contains { NicknamePermissionPolicy.allows($0, in: access) }
        }
    }

    struct Request {
        var action: ServerAdminAction
        var reason: String
        var done: String
        var then: () -> Void
    }

    struct Verification {
        var challenge: ServerAdminVerification
        var request: Request
        var error: String?
    }

    @ObservationIgnored let model: AppModel
    let guildID: GuildID
    let kind: Kind
    var path: [PadServerAdminRoute] = []
    private(set) var isBusy = false
    var failure: String?
    private(set) var notice: String?
    var verification: Verification?
    /// Advances after each accepted change, so pages read the server again.
    private(set) var revision = 0
    private(set) var settings: ServerSettings?
    private(set) var settingsError: String?
    private(set) var categories: [Channel] = []
    /// Members Discord returned to a search, and members changed here. The sidebar only holds the part of the list it has shown.
    private var members: [UserID: Member] = [:]
    private var removedMembers: Set<UserID> = []
    private(set) var users: [UserID: User] = [:]

    init(model: AppModel, guildID: GuildID, kind: Kind) {
        self.model = model
        self.guildID = guildID
        self.kind = kind
    }

    var provider: any ChatProvider { model.accountSession().provider }
    var guild: Guild? { model.serverRailGuildsByID[guildID] }

    // MARK: Permissions

    var access: NicknamePermissionPolicy.Context? {
        // The per-server role catalogue isn't observable; the open server's is, and changes with it.
        _ = model.guildRoles
        return model.memberManagementContext(in: guildID)
    }

    var isOwner: Bool { access?.isOwner == true }

    func can(_ permission: UInt64) -> Bool {
        access.map { NicknamePermissionPolicy.allows(permission, in: $0) } ?? false
    }

    func can(_ permission: UInt64, to member: Member) -> Bool {
        guard member.id != model.currentUser?.id, let access else { return false }
        // Discord refuses to time out administrators, whatever their rank.
        if permission == DiscordPermissionBits.moderateMembers, isAdministrator(member) { return false }
        return NicknamePermissionPolicy.canManageMember(member.id, roleIDs: Set(roleIDs(of: member)), permission: permission, in: access)
    }

    func canManage(_ role: GuildRole) -> Bool {
        access.map { NicknamePermissionPolicy.canManageRole(role, in: $0) } ?? false
    }

    private func isAdministrator(_ member: Member) -> Bool {
        roles(of: member).contains { ($0.permissions ?? 0) & DiscordPermissionBits.administrator != 0 }
    }

    // MARK: Server content

    /// Highest first.
    var roles: [GuildRole] {
        model.guildRoles.sorted { ($0.position, $1.id) > ($1.position, $0.id) }
    }

    var assignableRoles: [GuildRole] { roles.filter { !isEveryone($0) } }

    func isEveryone(_ role: GuildRole) -> Bool { role.id.rawValue == guildID.rawValue }

    func roleIDs(of member: Member) -> [RoleID] { member.roleIDs.isEmpty ? member.roles.map(\.id) : member.roleIDs }

    func roles(of member: Member) -> [GuildRole] {
        let ids = Set(roleIDs(of: member))
        return assignableRoles.filter { ids.contains($0.id) }
    }

    var allMembers: [Member] {
        var known = Dictionary(model.members.map { ($0.id, $0) }) { first, _ in first }
        known.merge(members) { _, found in found }
        return known.values
            .filter { !removedMembers.contains($0.id) && !$0.user.isWebhookIdentity }
            .sorted { $0.user.displayName.localizedStandardCompare($1.user.displayName) == .orderedAscending }
    }

    func member(_ id: UserID) -> Member? { members[id] ?? model.membersByID[id] }
    func user(_ id: UserID) -> User? { member(id)?.user ?? users[id] }
    func channel(_ id: ChannelID) -> Channel? { model.visibleChannels.first { $0.id == id } ?? categories.first { $0.id == id } }

    func remember(_ found: [Member]) {
        for member in found { members[member.id] = member }
    }

    func remember(_ found: [UserID: User]) { users.merge(found) { _, new in new } }

    func loadSettings() async {
        settingsError = nil
        do {
            settings = try await provider.serverSettings(in: guildID)
        } catch {
            if !Task.isCancelled { settingsError = error.localizedDescription }
        }
    }

    func loadCategories() async {
        do {
            categories = try await provider.serverCategories(in: guildID)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    // MARK: Changes

    func perform(_ action: ServerAdminAction, reason: String = "", done: String, then: @escaping () -> Void = {}) {
        send(Request(action: action, reason: reason, done: done, then: then), token: nil)
    }

    private func send(_ request: Request, token: String?) {
        guard !isBusy else { return }
        isBusy = true
        model.startAccountChildTask(account: model.accountSession()) { [self] model, account in
            defer { isBusy = false }
            do {
                try await account.provider.performServerAdmin(request.action, in: guildID, reason: request.reason, verification: token)
                guard model.isCurrentAccountSession(account) else { return }
                applyToMembers(request.action)
                verification = nil
                revision += 1
                show(request.done)
                request.then()
            } catch let ServerAdminError.verificationRequired(challenge) where !challenge.methods.isEmpty {
                verification = Verification(challenge: challenge, request: request)
            } catch ServerAdminError.verificationRequired {
                failure = "Discord wants to confirm this with a security key or text message. Make this change in Discord instead."
            } catch is CancellationError {
            } catch {
                // An alert can't open under the confirmation sheet, so that sheet shows the reason itself.
                if verification == nil { failure = error.localizedDescription } else { verification?.error = error.localizedDescription }
            }
        }
    }

    /// Confirms the account, then sends the same change once more.
    func verify(_ method: ServerAdminVerification.Method, code: String) {
        guard !isBusy, let pending = verification else { return }
        isBusy = true
        verification?.error = nil
        model.startAccountChildTask(account: model.accountSession()) { [self] _, account in
            do {
                let token = try await account.provider.verifyServerAdmin(ticket: pending.challenge.ticket, method: method, code: code)
                isBusy = false
                send(pending.request, token: token)
            } catch {
                isBusy = false
                verification?.error = error.localizedDescription
            }
        }
    }

    /// Discord doesn't send changes to members outside the loaded part of the list, so an accepted change is noted here.
    private func applyToMembers(_ action: ServerAdminAction) {
        switch action {
        case let .kick(id), let .ban(id, _):
            removedMembers.insert(id)
        case let .timeout(id, until):
            guard var member = member(id) else { return }
            member.communicationDisabledUntil = until
            members[id] = member
        case let .setRole(roleID, id, isAssigned):
            guard var member = member(id) else { return }
            member.roleIDs = roleIDs(of: member).filter { $0 != roleID } + (isAssigned ? [roleID] : [])
            let ids = Set(member.roleIDs)
            member.roles = roles.filter { ids.contains($0.id) }
            members[id] = member
        default: break
        }
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        AccessibilityNotification.Announcement(text).post()
        let shown = revision
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if revision == shown { withAnimation { notice = nil } }
        }
    }

    /// A control that saves as soon as it changes, and shows Discord's value until the change is accepted.
    func binding<Value: Equatable>(_ value: Value, done: String = "Saved", _ action: @escaping (Value) -> ServerAdminAction) -> Binding<Value> {
        Binding(get: { value }, set: { [self] new in if new != value { perform(action(new), done: done) } })
    }
}

/// The open visit. Sidebar rows are rebuilt as the server changes, which would reset view state and close the sheet.
@Observable
final class PadServerAdminPresentation {
    static let shared = PadServerAdminPresentation()
    var session: PadServerAdmin?
    /// Waits for the sheet to go, since a second presentation can't start under it.
    @ObservationIgnored private var afterDismissal: (() -> Void)?

    func close(then action: (() -> Void)? = nil) {
        afterDismissal = action
        session = nil
    }

    func finishDismissal() {
        guard session == nil else { return }
        afterDismissal?()
        afterDismissal = nil
    }
}

struct PadServerAdminHost: ViewModifier {
    let model: AppModel
    private let presentation = PadServerAdminPresentation.shared

    func body(content: Content) -> some View {
        content
            // A security check opens in the window beneath, so the sheet steps aside until it is answered.
            .sheet(isPresented: Binding(
                get: { presentation.session != nil && model.captcha.challenge == nil },
                set: { if !$0, model.captcha.challenge == nil { presentation.session = nil } }
            ), onDismiss: presentation.finishDismissal) {
                if let session = presentation.session { PadServerAdminSheet(session: session) }
            }
            .onChange(of: model.selectedGuildID) { _, guildID in
                if presentation.session?.guildID != guildID { presentation.session = nil }
            }
            .onChange(of: model.isSwitchingAccounts) { presentation.session = nil }
    }
}

/// The gavel and gear beside a server's name, each only for people who can use what it opens.
struct PadServerAdminButtons: View {
    let model: AppModel

    var body: some View {
        if let guildID = model.selectedGuildID {
            let moderates = PadServerAdmin.Kind.moderation.isAvailable(in: guildID, model: model)
            let manages = PadServerAdmin.Kind.settings.isAvailable(in: guildID, model: model)
            if moderates || manages {
                HStack(spacing: 8) {
                    if moderates { button("Moderation", opens: .moderation, in: guildID) { PadGavelIcon() } }
                    if manages { button("Server Settings", opens: .settings, in: guildID) { Image(systemName: "gearshape") } }
                }
            }
        }
    }

    private func button(
        _ label: String, opens kind: PadServerAdmin.Kind, in guildID: GuildID, @ViewBuilder icon: () -> some View
    ) -> some View {
        Button {
            PadServerAdminPresentation.shared.session = PadServerAdmin(model: model, guildID: guildID, kind: kind)
        } label: {
            icon()
                .font(.title3)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(label)
    }
}

/// SF Symbols has no gavel, so this is drawn to match the outlined gear beside it.
struct PadGavelIcon: View {
    @ScaledMetric(relativeTo: .title3) private var size = 22.0

    var body: some View {
        PadGavelShape()
            .stroke(style: StrokeStyle(lineWidth: size * 0.08, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

private nonisolated struct PadGavelShape: Shape {
    func path(in rect: CGRect) -> Path {
        var gavel = Path(roundedRect: CGRect(x: 0.24, y: 0.16, width: 0.32, height: 0.3), cornerRadius: 0.02)
        gavel.addRoundedRect(in: CGRect(x: 0.14, y: 0.11, width: 0.1, height: 0.4), cornerSize: CGSize(width: 0.04, height: 0.04))
        gavel.addRoundedRect(in: CGRect(x: 0.56, y: 0.11, width: 0.1, height: 0.4), cornerSize: CGSize(width: 0.04, height: 0.04))
        gavel.addRoundedRect(in: CGRect(x: 0.35, y: 0.46, width: 0.1, height: 0.56), cornerSize: CGSize(width: 0.05, height: 0.05))
        var path = gavel.applying(
            CGAffineTransform(translationX: 0.4, y: 0.31).rotated(by: -.pi / 4).translatedBy(x: -0.4, y: -0.31)
        )
        path.move(to: CGPoint(x: 0.08, y: 0.95))
        path.addLine(to: CGPoint(x: 0.5, y: 0.95))
        return path.applying(CGAffineTransform(scaleX: rect.width, y: rect.height))
    }
}
