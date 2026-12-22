import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

enum PadServerAdminRoute: Hashable {
    enum MemberAction: Hashable { case timeout, kick, ban }

    case members, member(UserID), memberAction(MemberAction, UserID), memberRoles(UserID), timeouts, bans
    case auditLog(UserID?), auditEntry(ServerAuditLogEntry)
    case overview, privacy, community, safety, invites, danger, newOwner, transfer(UserID)
    case roles, role(RoleID)
    case channels, newChannel, channel(ChannelID), channelPermissions(ChannelID, principal: String)

    /// Checked while the page is open too, so losing a permission closes it off at once.
    var permission: UInt64? {
        switch self {
        case .members, .member, .danger, .newOwner, .transfer: nil
        case .memberAction(.timeout, _), .timeouts: DiscordPermissionBits.moderateMembers
        case .memberAction(.kick, _): DiscordPermissionBits.kickMembers
        case .memberAction(.ban, _), .bans: DiscordPermissionBits.banMembers
        case .auditLog, .auditEntry: DiscordPermissionBits.viewAuditLog
        case .overview, .privacy, .community, .safety, .invites: DiscordPermissionBits.manageGuild
        case .roles, .role, .memberRoles, .channelPermissions: DiscordPermissionBits.manageRoles
        case .channels, .newChannel, .channel: DiscordPermissionBits.manageChannels
        }
    }

    var needsOwner: Bool {
        switch self {
        case .danger, .newOwner, .transfer: true
        default: false
        }
    }
}

struct PadServerAdminSheet: View {
    @Bindable var session: PadServerAdmin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack(path: $session.path) {
            page {
                switch session.kind {
                case .moderation: PadServerModerationPage(session: session)
                case .settings: PadServerSettingsPage(session: session)
                }
            }
            .navigationDestination(for: PadServerAdminRoute.self) { route in
                page {
                    if route.permission.map(session.can) ?? true, !route.needsOwner || session.isOwner {
                        PadServerAdminDestination(session: session, route: route)
                    } else {
                        ContentUnavailableView(
                            "No Longer Available", systemImage: "lock",
                            description: Text("Your permissions in this server changed.")
                        )
                    }
                }
            }
        }
        .tint(PadAccent.vivid)
        .presentationBackground { Color.clear.glassEffect(.regular, in: .rect).ignoresSafeArea() }
        .overlay(alignment: .bottom) { status }
        .sensoryFeedback(.success, trigger: session.revision)
        .interactiveDismissDisabled(session.isBusy)
        .alert("Couldn’t Make This Change", isPresented: Binding(
            get: { session.failure != nil }, set: { if !$0 { session.failure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.failure ?? "")
        }
        .sheet(isPresented: Binding(
            get: { session.verification != nil }, set: { if !$0 { session.verification = nil } }
        )) {
            if let verification = session.verification {
                PadServerAdminVerificationPage(session: session, verification: verification)
            }
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .disabled(session.isBusy)
            .scrollContentBackground(.hidden)
            .containerBackground(.clear, for: .navigation)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(session.isBusy)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { PadServerAdminPresentation.shared.close() }.disabled(session.isBusy)
                }
            }
    }

    @ViewBuilder private var status: some View {
        if session.isBusy || session.notice != nil {
            Group {
                if session.isBusy {
                    HStack(spacing: 10) { ProgressView(); Text("Working…") }
                } else if let notice = session.notice {
                    Label(notice, systemImage: "checkmark.circle.fill")
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: Capsule())
            .padding(.bottom, 12)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .allowsHitTesting(false)
        }
    }
}

private struct PadServerAdminDestination: View {
    let session: PadServerAdmin
    let route: PadServerAdminRoute

    var body: some View {
        switch route {
        case .members: PadServerMembersPage(session: session) { .member($0) }
        case let .member(id): PadServerMemberPage(session: session, userID: id)
        case let .memberAction(action, id): PadServerMemberActionPage(session: session, action: action, userID: id)
        case let .memberRoles(id): PadServerMemberRolesPage(session: session, userID: id)
        case .timeouts: PadServerTimeoutsPage(session: session)
        case .bans: PadServerBansPage(session: session)
        case let .auditLog(target): PadServerAuditLogPage(session: session, target: target)
        case let .auditEntry(entry): PadServerAuditEntryPage(session: session, entry: entry)
        case .overview: PadServerOverviewPage(session: session)
        case .privacy: PadServerPrivacyPage(session: session)
        case .community: PadServerCommunityPage(session: session)
        case .safety: PadServerSafetyPage(session: session)
        case .invites: PadServerInvitesPage(session: session)
        case .danger: PadServerDangerPage(session: session)
        case .newOwner: PadServerMembersPage(session: session) { .transfer($0) }
        case let .transfer(id): PadServerTransferPage(session: session, userID: id)
        case .roles: PadServerRolesPage(session: session)
        case let .role(id): PadServerRolePage(session: session, roleID: id)
        case .channels: PadServerChannelsPage(session: session)
        case .newChannel: PadServerNewChannelPage(session: session)
        case let .channel(id): PadServerChannelPage(session: session, channelID: id)
        case let .channelPermissions(id, principal):
            PadServerChannelPermissionsPage(session: session, channelID: id, principal: principal)
        }
    }
}

private struct PadServerAdminVerificationPage: View {
    let session: PadServerAdmin
    let verification: PadServerAdmin.Verification
    @State private var chosen: ServerAdminVerification.Method?
    @State private var code = ""

    private var method: ServerAdminVerification.Method { chosen ?? verification.challenge.methods[0] }

    var body: some View {
        NavigationStack {
            PadServerAdminForm {
                Section {
                    if verification.challenge.methods.count > 1 {
                        Picker("Confirm With", selection: Binding(get: { method }, set: { chosen = $0; code = "" })) {
                            ForEach(verification.challenge.methods, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                    if method == .password {
                        SecureField(method.title, text: $code).textContentType(.password)
                    } else {
                        TextField(method.title, text: $code)
                            .textContentType(method == .totp ? .oneTimeCode : nil)
                            .keyboardType(method == .totp ? .numberPad : .asciiCapable)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } footer: {
                    if let error = verification.error {
                        Text(error).foregroundStyle(.red)
                    } else {
                        Text("Discord asks for this before a sensitive change. SakuraCord sends it to Discord and doesn’t keep it.")
                    }
                }
                Section {
                    Button("Confirm") { session.verify(method, code: code.trimmingCharacters(in: .whitespaces)) }
                        .disabled(code.isEmpty || session.isBusy)
                }
            }
            .scrollContentBackground(.hidden)
            .containerBackground(.clear, for: .navigation)
            .navigationTitle("Confirm It’s You")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { session.verification = nil } }
            }
        }
        .tint(PadAccent.vivid)
        .presentationDetents([.medium])
        .interactiveDismissDisabled(session.isBusy)
    }
}

private extension ServerAdminVerification.Method {
    var title: String {
        switch self {
        case .totp: "Authenticator Code"
        case .backup: "Backup Code"
        case .password: "Password"
        }
    }
}

// MARK: Shared pieces

/// A form whose rows let the sheet's glass through.
struct PadServerAdminForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { Group { content }.padSettingsRow() }
    }
}

/// The main pages of a menu, as glass tiles two across.
struct PadServerAdminTiles<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: Content

    var body: some View {
        Section {
            GlassEffectContainer(spacing: 12) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12
                ) { content }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }
}

/// Opens a page, shown only to people allowed there: a row, or a tile inside `PadServerAdminTiles`.
struct PadServerAdminLink: View {
    let session: PadServerAdmin
    let title: String
    let symbol: String
    let tint: Color
    let route: PadServerAdminRoute
    let isTile: Bool

    init(
        _ title: String, symbol: String, tint: Color, to route: PadServerAdminRoute, in session: PadServerAdmin, isTile: Bool = false
    ) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.route = route
        self.session = session
        self.isTile = isTile
    }

    var body: some View {
        if route.permission.map(session.can) ?? true {
            if isTile {
                // Links sharing one form row would each claim the whole row's taps.
                Button { session.path.append(route) } label: {
                    VStack(alignment: .leading, spacing: 14) {
                        icon(size: 38)
                        Text(title).font(.headline)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .contentShape(.rect(cornerRadius: 24))
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
            } else {
                NavigationLink(value: route) { Label { Text(title) } icon: { icon(size: 28) } }
            }
        }
    }

    private func icon(size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: .rect(cornerRadius: size / 4))
            .accessibilityHidden(true)
    }
}

/// Content read from Discord: again after each change, and on request when it fails.
struct PadServerAdminLoad<Value: Sendable, Content: View>: View {
    private struct Attempt: Equatable { var revision: Int; var retries: Int }

    let session: PadServerAdmin
    let load: (any ChatProvider) async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var error: String?
    @State private var retries = 0

    var body: some View {
        Group {
            if let value {
                content(value)
            } else if let error {
                PadServerAdminRetry(message: error) { retries += 1 }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: Attempt(revision: session.revision, retries: retries)) {
            error = nil
            do {
                value = try await load(session.provider)
            } catch {
                guard !Task.isCancelled else { return }
                // A stale page would hide what the last change did.
                value = nil
                self.error = error.localizedDescription
            }
        }
    }
}

/// The same for pages that edit the server's own settings.
struct PadServerAdminSettingsLoad<Content: View>: View {
    let session: PadServerAdmin
    @ViewBuilder let content: (ServerSettings) -> Content

    var body: some View {
        Group {
            if let settings = session.settings {
                content(settings)
            } else if let error = session.settingsError {
                PadServerAdminRetry(message: error) { Task { await session.loadSettings() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: session.revision) { await session.loadSettings() }
    }
}

struct PadServerAdminRetry: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn’t Load", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: retry).buttonStyle(.glass)
        }
    }
}
