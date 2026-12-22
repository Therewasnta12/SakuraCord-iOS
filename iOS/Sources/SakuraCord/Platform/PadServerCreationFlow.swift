import MediaPipeline
import PhotosUI
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

struct PadServerCreationFlow: View {
    let model: AppModel
    @Bindable var creation: PadServerCreation
    let finish: (GuildID?) -> Void
    @State private var confirmsExit = false

    var body: some View {
        NavigationStack(path: $creation.path) {
            page(ServerCreationWelcomePage(creation: creation), title: "Create a Server")
                .navigationDestination(for: PadServerCreation.Step.self) { step in
                    switch step {
                    case .template: page(ServerCreationTemplatePage(model: model, creation: creation), title: "Templates")
                    case .details: page(ServerCreationDetailsPage(creation: creation), title: "Customize")
                    case .access: page(ServerCreationAccessPage(creation: creation), title: "Privacy")
                    case .community: page(ServerCreationCommunityPage(creation: creation), title: "Community")
                    case .review: page(ServerCreationReviewPage(creation: creation, create: create), title: "Review")
                    }
                }
        }
        .tint(PadAccent.vivid)
        .presentationBackground { Color.clear.glassEffect(.regular, in: .rect).ignoresSafeArea() }
        .disabled(creation.isCreating)
        .interactiveDismissDisabled(creation.hasChanges || creation.isCreating)
        .confirmationDialog("Discard this server?", isPresented: $confirmsExit, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { finish(nil) }
        } message: {
            Text("Nothing has been created yet, and what you entered will be lost.")
        }
        .alert("Couldn’t Create Server", isPresented: Binding(get: { creation.error != nil }, set: { if !$0 { creation.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(creation.error ?? "")
        }
        .alert("Your Server Was Created", isPresented: .constant(creation.notice != nil)) {
            Button("OK") { creation.acknowledgeNotice(finish: finish) }
        } message: {
            Text(creation.notice ?? "")
        }
    }

    private func page(_ content: some View, title: LocalizedStringKey) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(creation.isCreating)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        if creation.hasChanges { confirmsExit = true } else { finish(nil) }
                    }
                }
            }
    }

    private func create() { creation.create(in: model, finish: finish) }
}

/// A form whose rows let the sheet's glass through.
private struct ServerCreationForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            Group { content }.padSettingsRow()
        }
        .scrollContentBackground(.hidden)
        .containerBackground(.clear, for: .navigation)
    }
}

private struct ServerCreationWelcomePage: View {
    let creation: PadServerCreation

    var body: some View {
        ServerCreationForm {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 44))
                        .foregroundStyle(PadAccent.vivid)
                        .accessibilityHidden(true)
                    Text("Make a place for your people").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("Your server is where you and your friends hang out. Who is it for?")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                ServerCreationChoice(
                    title: "For a group of friends", detail: "A simple, private space with a text and a voice channel.", symbol: "person.2.fill"
                ) { creation.start(.friends) }
                ServerCreationChoice(
                    title: "For a community", detail: "Adds rules, announcements and safety tools for a larger group.", symbol: "building.2.fill"
                ) { creation.start(.community) }
                Button("Skip this question") { creation.start(nil) }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            } header: {
                Text("Create My Own")
            } footer: {
                Text("Either kind is private until you invite people.")
            }
            Section {
                ServerCreationChoice(
                    title: "Start from a template", detail: "Begin with channels and roles that are already set up.", symbol: "square.on.square"
                ) { creation.path = [.template] }
            }
        }
    }
}

private struct ServerCreationChoice: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title3).foregroundStyle(PadAccent.vivid).frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

private struct ServerCreationTemplatePage: View {
    /// Discord's own templates, which it publishes only as codes.
    private static let official: [(name: LocalizedStringKey, code: String)] = [
        ("Friends & Family", "hgM48av5Q69A"), ("Study Group", "FbwUwRp4j8Es"), ("Classroom", "fVfBazbqjhXg"),
        ("Clubs & Organizations", "Ctg7PUHcQmZu"), ("Creators & Hobbies", "6exdzMgjZgah"),
        ("Local Community", "64UDvRNCC52Y"), ("Global Community", "4sgbPdCjzAYU")
    ]

    let model: AppModel
    let creation: PadServerCreation
    @State private var link = ""
    @State private var requested: String?
    @State private var error: String?

    var body: some View {
        ServerCreationForm {
            if let template = creation.template {
                Section("Selected Template") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(template.name).font(.headline)
                        if let description = template.description, !description.isEmpty {
                            Text(description).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Channels") { Text(template.channelNames.formatted(.list(type: .and))) }
                }
            }
            Section {
                ForEach(Self.official, id: \.code) { option in
                    Button { requested = option.code } label: {
                        HStack {
                            Text(option.name).foregroundStyle(Color.primary)
                            Spacer()
                            if requested == option.code {
                                ProgressView()
                            } else if creation.template?.code == option.code {
                                Image(systemName: "checkmark").fontWeight(.semibold)
                            }
                        }
                    }
                    .accessibilityAddTraits(creation.template?.code == option.code ? .isSelected : [])
                }
            } header: {
                Text("From Discord")
            }
            Section {
                TextField("discord.new link or code", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(useLink)
                Button("Use Link", action: useLink).disabled(link.isEmpty)
            } header: {
                Text("Use a Link")
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .task(id: requested) { await load() }
        .serverCreationButton("Continue", isEnabled: creation.template != nil && requested == nil) {
            creation.kind = nil
            creation.path.append(.details)
        }
    }

    private func useLink() {
        if let code = ServerTemplate.code(from: link) { requested = code } else { error = "Enter a template link, such as discord.new/code." }
    }

    private func load() async {
        guard let code = requested else { return }
        error = nil
        do {
            let template = try await model.accountSession().provider.serverTemplate(code)
            guard !Task.isCancelled else { return }
            withAnimation { creation.template = template }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
        requested = nil
    }
}

private struct ServerCreationDetailsPage: View {
    @Bindable var creation: PadServerCreation
    @State private var selection: PhotosPickerItem?
    @State private var isPreparing = false
    @State private var iconError: String?

    var body: some View {
        ServerCreationForm {
            Section("Preview") {
                ServerCreationPreview(creation: creation)
            }
            Section {
                PhotosPicker(selection: $selection, matching: .images) { [hasIcon = creation.icon != nil, isPreparing] in
                    HStack {
                        Label(hasIcon ? "Change Icon" : "Choose Icon", systemImage: "photo")
                        Spacer()
                        if isPreparing { ProgressView() }
                    }
                }
                .disabled(isPreparing)
                if creation.icon != nil {
                    Button("Remove Icon", systemImage: "trash", role: .destructive) {
                        creation.icon = nil
                        selection = nil
                    }
                }
            } footer: {
                if let iconError { Text(iconError).foregroundStyle(.red) } else { Text("Optional. The center of the photo is used.") }
            }
            Section {
                TextField("Server name", text: $creation.name)
                    .serverCreationLimit($creation.name, ServerCreationDraft.nameLength.upperBound)
            } header: {
                Text("Name")
            } footer: {
                Text("Required, from 2 to 100 characters.")
            }
            Section {
                TextField("What is your server about?", text: $creation.description, axis: .vertical)
                    .lineLimit(2 ... 6)
                    .serverCreationLimit($creation.description, ServerCreationDraft.maximumDescriptionLength)
            } header: {
                Text("Description")
            } footer: {
                Text("Optional, up to 300 characters.")
            }
        }
        .task(id: selection) { await loadIcon() }
        .serverCreationButton("Continue", isEnabled: creation.hasValidName && !isPreparing) { creation.path.append(.access) }
    }

    private func loadIcon() async {
        guard let selection else { return }
        isPreparing = true
        iconError = nil
        defer { isPreparing = false }
        do {
            guard let data = try await selection.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
            let output = try await Task.detached {
                let source = try ProfileImageSource(data: data)
                return try ProfileImageProcessor.crop(source, geometry: ProfileImageCropGeometry(naturalSize: source.size, purpose: .avatar))
            }.value
            guard !Task.isCancelled else { return }
            creation.icon = ProfileImageUpload(
                data: output.data, mediaType: output.mediaType, description: "Server icon", isAnimated: output.isAnimated
            )
        } catch {
            guard !Task.isCancelled else { return }
            iconError = "That photo couldn’t be used. Try another one."
        }
    }
}

private struct ServerCreationPreview: View {
    let creation: PadServerCreation

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let icon = creation.icon, let image = UIImage(data: icon.data) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 60, height: 60)
                        .clipShape(.rect(cornerRadius: 18))
                } else {
                    GuildIconView(name: creation.trimmedName.isEmpty ? "?" : creation.trimmedName, iconURL: nil, size: 60, cornerRadius: 18)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(creation.trimmedName.isEmpty ? "Your server" : creation.trimmedName).font(.headline)
                if !creation.description.isEmpty {
                    Text(creation.description).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                }
                Text("1 member").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Discord makes every new server unlisted and invite-only, and grants Discovery only to established
/// Community servers, so the other choice in each pair is explained rather than offered.
private struct ServerCreationAccessPage: View {
    let creation: PadServerCreation

    var body: some View {
        ServerCreationForm {
            Section {
                ServerCreationAccessRow(
                    title: "Not discoverable", detail: "The server doesn’t appear in public discovery.", isAvailable: true
                )
                ServerCreationAccessRow(
                    title: "Discoverable", detail: "The server can appear in Discord’s public Server Discovery.", isAvailable: false
                )
            } header: {
                Text("Discoverability")
            } footer: {
                Text("Discord doesn’t list new servers. An established Community server can apply for Discovery later, in Discord’s server settings.")
            }
            Section {
                ServerCreationAccessRow(title: "Invite only", detail: "People need a valid invite to join.", isAvailable: true)
                ServerCreationAccessRow(
                    title: "Public joining", detail: "People can find the server in Discovery and join without an invite.", isAvailable: false
                )
            } header: {
                Text("Joining")
            } footer: {
                Text("Public joining needs Discovery. Making a Community server doesn’t make it public.")
            }
        }
        .serverCreationButton("Continue") { creation.path.append(creation.kind == .community ? .community : .review) }
    }
}

private struct ServerCreationAccessRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let isAvailable: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isAvailable {
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(PadAccent.vivid)
            } else {
                Text("Not yet").font(.caption).foregroundStyle(.secondary)
            }
        }
        .opacity(isAvailable ? 1 : 0.6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isAvailable ? .isSelected : [])
    }
}

private struct ServerCreationCommunityPage: View {
    @Bindable var creation: PadServerCreation

    var body: some View {
        ServerCreationForm {
            Section {
                Toggle("Enable Community Features", isOn: $creation.enablesCommunity.animation())
            } footer: {
                Text("Adds a rules channel and a private channel where Discord sends moderators updates. Turn this off to set it up later in Discord.")
            }
            if creation.enablesCommunity {
                Section {
                    TextField("One rule per line", text: $creation.rulesText, axis: .vertical).lineLimit(4 ... 12)
                    Toggle("Membership screening", isOn: $creation.community.screensMembers).disabled(creation.rules.isEmpty)
                } header: {
                    Text("Rules and Guidelines")
                } footer: {
                    if let problem = creation.rulesProblem {
                        Text(problem).foregroundStyle(.red)
                    } else {
                        Text("Your rules are posted in the rules channel. With screening on, new members must agree to them before they can talk.")
                    }
                }
                Section {
                    Toggle("Announcement channel", isOn: $creation.community.createsAnnouncementChannel)
                } footer: {
                    Text("A channel for news that other servers can follow.")
                }
                Section {
                    TextField("Welcome message", text: $creation.community.welcomeMessage, axis: .vertical)
                        .lineLimit(2 ... 4)
                        .serverCreationLimit($creation.community.welcomeMessage, ServerCommunitySetup.maximumWelcomeMessageLength)
                } header: {
                    Text("Welcome Screen")
                } footer: {
                    Text("Shown to new members with links to your rules and announcements. Leave it empty for no welcome screen.")
                }
                Section {
                    Picker("Verification", selection: $creation.community.verification) {
                        ForEach(ServerVerificationLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    LabeledContent("Media scanning", value: "All members")
                } header: {
                    Text("Moderation and Safety")
                } footer: {
                    Text("\(creation.community.verification.detail) Discord requires Community servers to scan media from every member.")
                }
            }
        }
        .serverCreationButton("Continue", isEnabled: !creation.enablesCommunity || creation.rulesProblem == nil) {
            creation.path.append(.review)
        }
    }
}

private extension ServerVerificationLevel {
    var title: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .highest: "Highest"
        }
    }

    var detail: String {
        switch self {
        case .low: "Members need a verified email address."
        case .medium: "Members need a Discord account older than 5 minutes."
        case .high: "Members must have been in the server for 10 minutes."
        case .highest: "Members need a verified phone number."
        }
    }
}

private struct ServerCreationReviewPage: View {
    let creation: PadServerCreation
    let create: () -> Void

    var body: some View {
        let draft = creation.draft
        ServerCreationForm {
            Section {
                ServerCreationPreview(creation: creation)
                LabeledContent("Type", value: typeName)
                if draft.icon == nil { LabeledContent("Icon", value: "None") }
                if draft.description.isEmpty { LabeledContent("Description", value: "None") }
            } header: {
                header("Server", editing: .details)
            }
            Section {
                LabeledContent("Discoverability", value: "Not discoverable")
                LabeledContent("Joining", value: "Invite only")
            } header: {
                header("Privacy", editing: .access)
            }
            if creation.kind == .community {
                Section {
                    if let community = draft.community {
                        LabeledContent("Rules", value: community.rules.isEmpty ? "None yet" : community.rules.count.formatted())
                        LabeledContent("Membership screening", value: community.screensMembers ? "On" : "Off")
                        LabeledContent("Announcement channel", value: community.createsAnnouncementChannel ? "Yes" : "No")
                        LabeledContent("Welcome screen", value: community.welcomeMessage.isEmpty ? "Off" : "On")
                        LabeledContent("Verification", value: community.verification.title)
                    } else {
                        LabeledContent("Community features", value: "Off")
                    }
                } header: {
                    header("Community", editing: .community)
                }
            }
        }
        .serverCreationButton("Create Server", isLoading: creation.isCreating, action: create)
    }

    private var typeName: String {
        if let template = creation.template { return template.name }
        return switch creation.kind {
        case .friends: "Group of friends"
        case .community: "Community"
        case nil: "Not specified"
        }
    }

    private func header(_ title: LocalizedStringKey, editing step: PadServerCreation.Step) -> some View {
        HStack {
            Text(title)
            Spacer()
            Button("Edit") { creation.edit(step) }.font(.subheadline)
        }
    }
}

private extension View {
    func serverCreationButton(
        _ title: LocalizedStringKey, isEnabled: Bool = true, isLoading: Bool = false, action: @escaping () -> Void
    ) -> some View {
        safeAreaBar(edge: .bottom) {
            Button(action: action) {
                ZStack {
                    Text(title).opacity(isLoading ? 0 : 1)
                    if isLoading { ProgressView() }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(!isEnabled || isLoading)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    /// Discord counts UTF-16 units.
    func serverCreationLimit(_ text: Binding<String>, _ limit: Int) -> some View {
        onChange(of: text.wrappedValue) { _, value in
            guard value.utf16.count > limit else { return }
            var trimmed = value
            while trimmed.utf16.count > limit { trimmed.removeLast() }
            text.wrappedValue = trimmed
        }
    }
}
