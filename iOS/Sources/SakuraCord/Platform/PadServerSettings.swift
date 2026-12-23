import DiscordProtocol
import MediaPipeline
import PhotosUI
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

struct PadServerSettingsPage: View {
    let session: PadServerAdmin

    var body: some View {
        PadServerAdminForm {
            if let guild = session.guild {
                Section {
                    VStack(spacing: 8) {
                        GuildIconView(name: guild.name, iconURL: guild.iconURL, size: 72, cornerRadius: 20)
                            .overlay { Color.clear.glassEffect(.clear, in: .rect(cornerRadius: 20)) }
                        Text(guild.name).font(.title3.bold()).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            PadServerAdminTiles {
                PadServerAdminLink("Overview", symbol: "info", tint: .gray, to: .overview, in: session, isTile: true)
                PadServerAdminLink("Channels", symbol: "number", tint: .blue, to: .channels, in: session, isTile: true)
                PadServerAdminLink("Members", symbol: "person.2.fill", tint: .green, to: .members, in: session, isTile: true)
                PadServerAdminLink("Roles", symbol: "person.badge.key.fill", tint: .orange, to: .roles, in: session, isTile: true)
            }
            Section {
                PadServerAdminLink("Invites", symbol: "link", tint: .green, to: .invites, in: session)
                PadServerAdminLink("Privacy & Discovery", symbol: "eye.fill", tint: .indigo, to: .privacy, in: session)
                PadServerAdminLink("Community", symbol: "building.2.fill", tint: .teal, to: .community, in: session)
            }
            Section {
                PadServerAdminLink("Safety & Moderation", symbol: "shield.lefthalf.filled", tint: .indigo, to: .safety, in: session)
                PadServerAdminLink("Bans", symbol: "nosign", tint: .red, to: .bans, in: session)
                PadServerAdminLink("Audit Log", symbol: "list.bullet.clipboard.fill", tint: .teal, to: .auditLog(nil), in: session)
            }
            if session.isOwner {
                Section { PadServerAdminLink("Danger Zone", symbol: "exclamationmark.triangle.fill", tint: .red, to: .danger, in: session) }
            }
        }
        .navigationTitle("Server Settings")
    }
}

struct PadServerOverviewPage: View {
    let session: PadServerAdmin

    var body: some View {
        PadServerAdminSettingsLoad(session: session) { PadServerOverviewForm(session: session, settings: $0) }
            .navigationTitle("Overview")
    }
}

private struct PadServerOverviewForm: View {
    let session: PadServerAdmin
    let settings: ServerSettings
    @State private var name: String
    @State private var description: String
    @State private var selection: PhotosPickerItem?
    @State private var isPreparing = false

    init(session: PadServerAdmin, settings: ServerSettings) {
        self.session = session
        self.settings = settings
        _name = State(initialValue: settings.name)
        _description = State(initialValue: settings.description)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isValid: Bool { (2 ... 100).contains(trimmedName.utf16.count) && description.utf16.count <= 300 }

    private var changes: [ServerSetting] {
        (trimmedName == settings.name ? [] : [.name(trimmedName)]) + (description == settings.description ? [] : [.description(description)])
    }

    var body: some View {
        PadServerAdminForm {
            Section("Icon") {
                HStack(spacing: 14) {
                    GuildIconView(name: settings.name, iconURL: session.guild?.iconURL, size: 56, cornerRadius: 16)
                    PhotosPicker("Change Icon", selection: $selection, matching: .images).disabled(isPreparing)
                    Spacer()
                    if isPreparing { ProgressView() }
                }
                if session.guild?.iconURL != nil {
                    Button("Remove Icon", role: .destructive) { session.perform(.updateServer([.icon(nil)]), done: "Icon removed") }
                }
            }
            Section("Name") { TextField("Server Name", text: $name) }
            Section {
                TextField("What is this server about?", text: $description, axis: .vertical).lineLimit(3...)
            } header: {
                Text("Description")
            } footer: {
                if !isValid { Text("Use 2–100 characters for the name and at most 300 for the description.").foregroundStyle(.red) }
            }
            Section {
                Button("Save Changes") { session.perform(.updateServer(changes), done: "Server updated") }
                    .disabled(changes.isEmpty || !isValid)
            }
            Section("Details") {
                LabeledContent("Server ID", value: session.guildID.description).textSelection(.enabled)
                LabeledContent("Created", value: session.guildID.createdAt.formatted(date: .long, time: .omitted))
                if let owner = settings.ownerID {
                    LabeledContent("Owner", value: session.user(owner)?.displayName ?? owner.description)
                        .task { await resolve(owner) }
                }
            }
        }
        .task(id: selection) { await uploadIcon() }
    }

    private func resolve(_ owner: UserID) async {
        guard session.user(owner) == nil else { return }
        // The ID stays on screen when Discord can't name the owner.
        session.remember((try? await session.provider.resolveMembers(in: session.guildID, userIDs: [owner])) ?? [])
    }

    private func uploadIcon() async {
        guard let selection else { return }
        isPreparing = true
        defer { isPreparing = false; self.selection = nil }
        do {
            guard let data = try await selection.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
            let output = try await Task.detached {
                let source = try ProfileImageSource(data: data)
                return try ProfileImageProcessor.crop(source, geometry: ProfileImageCropGeometry(naturalSize: source.size, purpose: .avatar))
            }.value
            let icon = ProfileImageUpload(data: output.data, mediaType: output.mediaType, description: "Server icon", isAnimated: output.isAnimated)
            session.perform(.updateServer([.icon(icon)]), done: "Icon updated")
        } catch {
            guard !Task.isCancelled else { return }
            session.failure = "That photo couldn’t be used. Try another one."
        }
    }
}

private let verificationLevels: [(Int, String)] = [
    (0, "None"), (1, "Verified email"), (2, "On Discord for 5 minutes"), (3, "In the server for 10 minutes"), (4, "Verified phone")
]

struct PadServerPrivacyPage: View {
    let session: PadServerAdmin

    var body: some View {
        PadServerAdminSettingsLoad(session: session) { settings in
            PadServerAdminForm {
                Section {
                    Picker("New Members Need", selection: session.binding(settings.verificationLevel) { .updateServer([.verificationLevel($0)]) }) {
                        ForEach(verificationLevels, id: \.0) { Text($0.1).tag($0.0) }
                    }
                } header: {
                    Text("Joining")
                } footer: {
                    Text("Members without a role must meet this before they can talk.")
                }
                Section {
                    Toggle("Pause Invites", isOn: session.binding(settings.has(.invitesPaused)) { .setFeature(.invitesPaused, isEnabled: $0) })
                } footer: {
                    Text("No one can join while invites are paused. Existing links work again when you turn this off.")
                }
                Section {
                    Toggle("Show in Server Discovery", isOn: session.binding(settings.has(.discoverable)) { .setFeature(.discoverable, isEnabled: $0) })
                        .disabled(!session.can(DiscordPermissionBits.administrator) || !settings.has(.community))
                } footer: {
                    Text("Lets anyone find the server. It needs Community, Administrator, and Discord’s own size and safety requirements.")
                }
            }
        }
        .navigationTitle("Privacy & Discovery")
    }
}

struct PadServerCommunityPage: View {
    let session: PadServerAdmin

    var body: some View {
        PadServerAdminSettingsLoad(session: session) { settings in
            let isCommunity = settings.has(.community)
            PadServerAdminForm {
                Section {
                    Toggle("Community Server", isOn: session.binding(isCommunity) { .setFeature(.community, isEnabled: $0) })
                        .disabled(!session.can(DiscordPermissionBits.administrator))
                } footer: {
                    Text(isCommunity
                        ? "Adds rules, announcements, a welcome screen and member screening."
                        : "Turning this on also requires a verified email, scans everyone’s media, sets notifications to mentions only, "
                            + "and creates rules and updates channels if there are none. Only administrators can change it.")
                }
                Section {
                    channel("Welcome Messages", settings.systemChannelID) { .systemChannel($0) }
                    if isCommunity {
                        channel("Rules or Guidelines", settings.rulesChannelID, isRequired: true) { .rulesChannel($0) }
                        channel("Discord Updates", settings.updatesChannelID, isRequired: true) { .updatesChannel($0) }
                    }
                } header: {
                    Text("Channels")
                } footer: {
                    if isCommunity { Text("To make announcements, add an announcement channel in Channels.") }
                }
                if isCommunity {
                    PadServerWelcomeSections(session: session)
                }
            }
        }
        .navigationTitle("Community")
    }

    private func channel(
        _ title: String, _ value: ChannelID?, isRequired: Bool = false, _ setting: @escaping (ChannelID?) -> ServerSetting
    ) -> some View {
        PadServerChannelPicker(title: title, session: session, isRequired: isRequired, selection: session.binding(value) { .updateServer([setting($0)]) })
    }
}

/// A server text channel, or none.
private struct PadServerChannelPicker: View {
    let title: String
    let session: PadServerAdmin
    var isRequired = false
    let selection: Binding<ChannelID?>

    var body: some View {
        let channels = session.model.visibleChannels.filter { $0.kind == .text }
        Picker(title, selection: selection) {
            if !isRequired || selection.wrappedValue == nil { Text("None").tag(ChannelID?.none) }
            if let id = selection.wrappedValue, !channels.contains(where: { $0.id == id }) {
                Text(session.channel(id)?.name ?? "Hidden channel").tag(ChannelID?.some(id))
            }
            ForEach(channels) { Text("#\($0.name)").tag(ChannelID?.some($0.id)) }
        }
    }
}

private struct PadServerWelcomeSections: View {
    let session: PadServerAdmin
    @State private var saved: ServerWelcomeSettings?
    @State private var draft = ServerWelcomeSettings()
    @State private var rulesText = ""
    @State private var error: String?

    private var rules: [String] {
        rulesText.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var rulesAreValid: Bool {
        rules.count <= 16 && rules.allSatisfy { $0.utf16.count <= 300 } && !(draft.isScreeningEnabled && rules.isEmpty)
    }

    var body: some View {
        Group {
            if let saved {
                Section {
                    Toggle("Welcome Screen", isOn: $draft.isWelcomeEnabled)
                    TextField("Welcome message", text: $draft.welcomeDescription, axis: .vertical)
                    Button("Save Welcome Screen") {
                        session.perform(
                            .updateWelcomeScreen(isEnabled: draft.isWelcomeEnabled, description: draft.welcomeDescription), done: "Welcome screen saved"
                        )
                    }
                    .disabled(
                        (draft.isWelcomeEnabled, draft.welcomeDescription) == (saved.isWelcomeEnabled, saved.welcomeDescription)
                            || draft.welcomeDescription.utf16.count > 140
                    )
                } header: {
                    Text("Welcome Screen")
                } footer: {
                    Text("Shown to new members, up to 140 characters. The channels it suggests are kept as they are.")
                }
                Section {
                    Toggle("Members Must Agree to Rules", isOn: $draft.isScreeningEnabled)
                    TextField("One rule per line", text: $rulesText, axis: .vertical).lineLimit(4...)
                    Button("Save Rules") {
                        session.perform(.updateScreening(isEnabled: draft.isScreeningEnabled, rules: rules), done: "Rules saved")
                    }
                    .disabled(!rulesAreValid || (draft.isScreeningEnabled == saved.isScreeningEnabled && rules == saved.rules))
                } header: {
                    Text("Rules Screening")
                } footer: {
                    Text("New members agree to these before they can talk. Up to 16 rules of 300 characters.")
                        .foregroundStyle(rulesAreValid ? Color.secondary : .red)
                }
            } else {
                Section {
                    if let error { Text(error).foregroundStyle(.secondary) } else { ProgressView() }
                }
            }
        }
        .task(id: session.revision) { await load() }
    }

    private func load() async {
        do {
            let loaded = try await session.provider.serverWelcomeSettings(in: session.guildID)
            // Another section's save reads this again; a draft being typed here is left alone.
            if draft.isWelcomeEnabled == saved?.isWelcomeEnabled ?? false, draft.welcomeDescription == saved?.welcomeDescription ?? "" {
                draft.isWelcomeEnabled = loaded.isWelcomeEnabled
                draft.welcomeDescription = loaded.welcomeDescription
            }
            if draft.isScreeningEnabled == saved?.isScreeningEnabled ?? false, rules == saved?.rules ?? [] {
                draft.isScreeningEnabled = loaded.isScreeningEnabled
                rulesText = loaded.rules.joined(separator: "\n")
            }
            saved = loaded
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

struct PadServerSafetyPage: View {
    let session: PadServerAdmin

    var body: some View {
        PadServerAdminSettingsLoad(session: session) { settings in
            PadServerAdminForm {
                Section {
                    Picker("Verification", selection: session.binding(settings.verificationLevel) { .updateServer([.verificationLevel($0)]) }) {
                        ForEach(verificationLevels, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    Picker("Hide Explicit Media", selection: session.binding(settings.contentFilter) { .updateServer([.contentFilter($0)]) }) {
                        Text("Don’t scan").tag(0)
                        Text("From members without roles").tag(1)
                        Text("From everyone").tag(2)
                    }
                    Picker("Notify Members For", selection: session.binding(settings.defaultNotifications) { .updateServer([.defaultNotifications($0)]) }) {
                        Text("All messages").tag(0)
                        Text("Mentions only").tag(1)
                    }
                } header: {
                    Text("Defaults")
                } footer: {
                    if settings.has(.community) { Text("A Community server must keep verification on and scan media from everyone.") }
                }
                Section {
                    PadServerChannelPicker(
                        title: "Safety Alerts", session: session,
                        selection: session.binding(settings.safetyAlertsChannelID) { .updateServer([.safetyAlertsChannel($0)]) }
                    )
                } header: {
                    Text("Moderation Notifications")
                } footer: {
                    Text("Where Discord posts raid and safety alerts.")
                }
                PadServerAutoModSections(session: session)
            }
        }
        .navigationTitle("Safety & Moderation")
    }
}

private struct PadServerAutoModSections: View {
    let session: PadServerAdmin
    @State private var rules: [ServerAutoModRule]?
    @State private var error: String?
    @State private var name = ""
    @State private var words = ""
    @State private var deleting: ServerAutoModRule?

    private var keywords: [String] {
        words.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var body: some View {
        Section("AutoMod Rules") {
            if let rules {
                ForEach(rules) { rule in
                    Toggle(isOn: session.binding(rule.isEnabled) { .setAutoModRule(id: rule.id, isEnabled: $0) }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name)
                            Text(detail(rule)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { deleting = rule }.tint(.red) }
                    .contextMenu { Button("Delete Rule", systemImage: "trash", role: .destructive) { deleting = rule } }
                }
                if rules.isEmpty { Text("No rules yet").foregroundStyle(.secondary) }
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .task(id: session.revision) {
            do {
                rules = try await session.provider.serverAutoModRules(in: session.guildID)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
        .confirmationDialog(
            "Delete “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting
        ) { rule in
            Button("Delete Rule", role: .destructive) { session.perform(.deleteAutoModRule(id: rule.id), done: "Rule deleted") }
        }
        Section {
            TextField("Rule name", text: $name)
            TextField("Words, separated by commas", text: $words, axis: .vertical).textInputAutocapitalization(.never)
            Button("Add Rule") {
                session.perform(.createKeywordRule(name: name.trimmingCharacters(in: .whitespaces), keywords: keywords), done: "Rule added") {
                    name = ""
                    words = ""
                }
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || keywords.isEmpty || keywords.contains { $0.utf16.count > 60 })
        } header: {
            Text("Block Words")
        } footer: {
            Text(verbatim: "Blocks messages containing any of these. Use * to match part of a word, like *spam*. Each can be up to 60 characters.")
        }
    }

    private func detail(_ rule: ServerAutoModRule) -> String {
        switch rule.triggerType {
        case 1: rule.keywords.isEmpty ? "Blocked words" : rule.keywords.formatted(.list(type: .or))
        case 3: "Suspected spam"
        case 4: "Commonly flagged words"
        case 5: "Too many mentions"
        case 6: "Words in member profiles"
        default: "Set up in Discord"
        }
    }
}

struct PadServerInvitesPage: View {
    let session: PadServerAdmin
    @State private var revoking: ServerActiveInvite?

    var body: some View {
        PadServerAdminLoad(session: session, load: { [guildID = session.guildID] in try await $0.serverInvites(in: guildID) }) { invites in
            PadServerAdminForm {
                if let guild = session.guild, session.model.serverInviteChannel(for: session.guildID) != nil {
                    Section {
                        Button("Create Invite", systemImage: "plus") {
                            let model = session.model
                            PadServerAdminPresentation.shared.close { model.presentServerInviteCreation(for: guild) }
                        }
                    } footer: {
                        Text("Choose when it expires and how many people can use it.")
                    }
                }
                Section("Active Invites") {
                    ForEach(invites) { row($0) }
                    if invites.isEmpty { Text("No active invites").foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle("Invites")
        .confirmationDialog(
            "Revoke this invite?",
            isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }), titleVisibility: .visible, presenting: revoking
        ) { invite in
            Button("Revoke", role: .destructive) { session.perform(.revokeInvite(code: invite.code), done: "Invite revoked") }
        } message: { invite in
            Text("discord.gg/\(invite.code) will stop working.")
        }
    }

    private func row(_ invite: ServerActiveInvite) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(invite.code).font(.body.monospaced())
                Text([invite.channelName.map { "#\($0)" }, invite.inviterName.map { "by \($0)" }].compactMap(\.self).joined(separator: " · "))
                    .font(.caption)
                Group {
                    Text(invite.maxUses == 0 ? "\(invite.uses) uses" : "\(invite.uses) of \(invite.maxUses) uses")
                    if let end = invite.expiresAt { Text("Expires \(end, format: .relative(presentation: .named))") } else { Text("Never expires") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if let url = URL(string: "https://discord.gg/\(invite.code)") {
                ShareLink(item: url) { rowIcon("Share", symbol: "square.and.arrow.up") }.buttonStyle(.borderless)
            }
            Button(role: .destructive) { revoking = invite } label: { rowIcon("Revoke", symbol: "trash") }
                .buttonStyle(.borderless)
                .tint(.red)
        }
    }

    private func rowIcon(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

// MARK: Danger zone

struct PadServerDangerPage: View {
    let session: PadServerAdmin
    @State private var typedName = ""
    @State private var confirmsDeletion = false

    private var name: String { session.guild?.name ?? "" }

    var body: some View {
        PadServerAdminForm {
            Section {
                PadServerAdminLink("Transfer Ownership", symbol: "crown.fill", tint: .orange, to: .newOwner, in: session)
            } footer: {
                Text("The new owner gets full control, and only they can give it back.")
            }
            Section {
                TextField("Type the server’s name", text: $typedName).autocorrectionDisabled().textInputAutocapitalization(.never)
                Button("Delete Server", role: .destructive) { confirmsDeletion = true }
                    .disabled(name.isEmpty || typedName != name)
            } header: {
                Text("Delete Server")
            } footer: {
                Text("Permanently deletes every channel, message and role for everyone. Type “\(name)” to confirm.")
            }
        }
        .navigationTitle("Danger Zone")
        .confirmationDialog("Delete \(name) forever?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
            Button("Delete Forever", role: .destructive) {
                session.perform(.deleteServer, done: "Server deleted") { PadServerAdminPresentation.shared.close() }
            }
        } message: {
            Text("This can’t be undone.")
        }
    }
}

struct PadServerTransferPage: View {
    let session: PadServerAdmin
    let userID: UserID
    @State private var typedName = ""
    @State private var code = ""
    @State private var confirms = false

    private var name: String { session.guild?.name ?? "" }
    private var isEligible: Bool { userID != session.model.currentUser?.id && session.user(userID)?.isBot == false }

    var body: some View {
        let owner = session.user(userID)?.displayName ?? "this member"
        PadServerAdminForm {
            if let member = session.member(userID) {
                Section("New Owner") { PadServerMemberRow(session: session, member: member) }
            }
            if isEligible {
                Section {
                    TextField("Emailed code", text: $code).textContentType(.oneTimeCode).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Email Me a Code") { session.perform(.requestTransferCode, done: "Code sent to your email") }
                } footer: {
                    Text("Only needed if your account doesn’t use two-factor authentication. Otherwise Discord asks for your authenticator code next.")
                }
                Section {
                    TextField("Type the server’s name", text: $typedName).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Transfer Ownership", role: .destructive) { confirms = true }.disabled(name.isEmpty || typedName != name)
                } footer: {
                    Text("\(owner) will own \(name), and you’ll keep only the roles you have. Type “\(name)” to confirm.")
                }
            } else {
                Section { Text("Choose another person. You can’t transfer a server to yourself or a bot.") }
            }
        }
        .navigationTitle("Transfer Ownership")
        .confirmationDialog("Make \(owner) the owner?", isPresented: $confirms, titleVisibility: .visible) {
            Button("Transfer Ownership", role: .destructive) {
                let code = code.trimmingCharacters(in: .whitespaces)
                session.perform(.transferOwnership(userID, code: code.isEmpty ? nil : code), done: "\(owner) is now the owner") { session.path = [] }
            }
        } message: {
            Text("You can’t undo this yourself.")
        }
    }
}
