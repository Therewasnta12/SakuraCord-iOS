@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// Opens the About page for the server picked from the rail's menu.
struct PadServerAboutSheet: ViewModifier {
    let model: AppModel
    @Binding var guild: Guild?
    /// Where a tapped result leads. It waits for the page to close, as a profile is a sheet of its own.
    @State private var destination: (() -> Void)?

    func body(content: Content) -> some View {
        content.sheet(item: $guild, onDismiss: {
            destination?()
            destination = nil
        }, content: { guild in
            PadServerAbout(model: model, guild: guild) {
                destination = $0
                self.guild = nil
            }
        })
    }
}

/// A server at a glance: pick a channel, or all of them, and look through what it holds.
private struct PadServerAbout: View {
    let model: AppModel
    let guild: Guild
    let leave: (@escaping () -> Void) -> Void
    @State private var loader: PadServerAboutLoader
    @State private var channelID: ChannelID?
    @State private var tab = PadServerAboutTab.media
    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, guild: Guild, leave: @escaping (@escaping () -> Void) -> Void) {
        self.model = model
        self.guild = guild
        self.leave = leave
        _loader = State(initialValue: PadServerAboutLoader(model: model, guild: guild))
    }

    var body: some View {
        let channels = loader.channels
        let channel = channels.first { $0.id == channelID }
        let request = PadServerAboutLoader.Request(
            channelID: channel?.id, tab: tab, text: searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        // Without a channel only a restricted server is held back; its search leaves restricted channels out.
        let isRestricted = (channel ?? (guild.isAgeRestricted ? channels.first : nil))
            .map { model.inboxRequiresAgeAgreement(channelID: $0.id, guildID: guild.id) } ?? false
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12, pinnedViews: .sectionHeaders) {
                    header(channels: channels, selected: channel)
                    Section {
                        if isRestricted {
                            ContentUnavailableView(
                                "Age-Restricted", systemImage: "exclamationmark.triangle",
                                description: Text("Open the channel itself to see what it contains.")
                            )
                        } else {
                            results(request, channels: channels)
                        }
                    } header: {
                        PadServerAboutChips {
                            ForEach(PadServerAboutTab.available(in: channel), id: \.self) { item in
                                PadServerAboutChip(title: item.rawValue, isSelected: item == tab) { tab = item }
                            }
                        }
                    }
                }
                .padding(.bottom, 20)
            }
            .padThemedPage()
            .searchable(text: $searchText, prompt: "Search \(tab.rawValue.lowercased())")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
        }
        .presentationDetents([.large])
        .onChange(of: channelID) {
            let available = PadServerAboutTab.available(in: channels.first { $0.id == channelID })
            // A forum's posts and a text channel's threads stand in for each other.
            if !available.contains(tab) { tab = [.forums, .threads].first(where: available.contains) ?? .media }
        }
        .task(id: request) {
            if !isRestricted { await loader.load(request) }
        }
    }

    private func header(channels: [Channel], selected: Channel?) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 12) {
                GuildIconView(name: guild.name, iconURL: guild.iconURL, size: 72, cornerRadius: 20)
                Text(guild.name)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .padding(.horizontal, 16)
            PadServerAboutChips {
                PadServerAboutChip(title: "All", isSelected: selected == nil) { channelID = nil }
                ForEach(channels) { channel in
                    PadServerAboutChip(
                        title: channel.name, systemImage: icon(of: channel), isSelected: channel.id == selected?.id
                    ) { channelID = channel.id }
                }
            }
            let moderates = PadServerAdmin.Kind.moderation.isAvailable(in: guild.id, model: model)
            let manages = PadServerAdmin.Kind.settings.isAvailable(in: guild.id, model: model)
            if moderates || manages {
                GlassEffectContainer(spacing: 24) {
                    HStack(spacing: 24) {
                        if moderates { action("Moderation", opens: .moderation) { PadGavelIcon() } }
                        if manages { action("Settings", opens: .settings) { Image(systemName: "gearshape") } }
                    }
                }
            }
        }
    }

    private func action(
        _ title: String, opens kind: PadServerAdmin.Kind, @ViewBuilder icon: () -> some View
    ) -> some View {
        VStack(spacing: 6) {
            Button { leave { administer(kind) } } label: { icon().font(.title2).frame(width: 36, height: 36) }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(title)
            Text(title).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }

    /// Administration reads the open server's roles and channels, so this server is opened first.
    private func administer(_ kind: PadServerAdmin.Kind) {
        model.selectGuild(guild.id)
        Task {
            await model.guildActivationTask?.value
            guard model.selectedGuildID == guild.id else { return }
            PadServerAdminPresentation.shared.session = PadServerAdmin(model: model, guildID: guild.id, kind: kind)
        }
    }

    @ViewBuilder
    private func results(_ request: PadServerAboutLoader.Request, channels: [Channel]) -> some View {
        if tab == .forums, request.channelID == nil {
            let forums = channels.filter {
                $0.kind == .forum && (request.text.isEmpty || $0.name.localizedStandardContains(request.text))
            }
            ForEach(forums) { forum in
                row { channelID = forum.id } label: { Label(forum.name, systemImage: icon(of: forum)) }
            }
            if forums.isEmpty { empty(request) }
        } else if tab == .messages, request.text.isEmpty {
            ContentUnavailableView(
                "Search Messages", systemImage: "text.magnifyingglass",
                description: Text("Type in the search field to find messages.")
            )
        } else if loader.request != request || loader.isLoading {
            ProgressView().padding(.vertical, 40)
        } else {
            let hasResults = switch tab {
            case .media: !mediaItems.isEmpty
            case .files: !fileItems.isEmpty
            case .messages, .pins, .links: !loader.messages.isEmpty
            case .threads, .forums: !loader.threads.isEmpty
            case .members: !loader.members.isEmpty
            }
            switch tab {
            case .media: mediaGrid
            case .files: files
            case .messages, .pins, .links: messages
            case .threads, .forums: threads
            case .members: members
            }
            if let error = loader.errorMessage {
                ContentUnavailableView {
                    Label("Couldn’t Load \(tab.rawValue)", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await loader.load(request) } }.buttonStyle(.glass)
                }
            } else if loader.nextOffset != nil {
                // Loading on scroll would run through page after page when a filter leaves nothing to scroll.
                Button("Load More") { Task { await loader.loadMore() } }
                    .buttonStyle(.glass)
                    .disabled(loader.isLoadingMore)
            } else if !hasResults {
                empty(request)
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20) }
        }
    }

    /// Says what a list leaves out, where Discord gives no way to list everything.
    private var note: String? {
        guard searchText.isEmpty else { return nil }
        return switch tab {
        case .threads where channelID == nil: "Pick a channel to see its older threads."
        case .members: "Search by name to find anyone in this server."
        default: nil
        }
    }

    @ViewBuilder
    private func empty(_ request: PadServerAboutLoader.Request) -> some View {
        if request.text.isEmpty {
            ContentUnavailableView("No \(tab.rawValue)", systemImage: "tray")
        } else {
            ContentUnavailableView.search(text: request.text)
        }
    }

    // MARK: Results

    private struct AttachmentItem: Identifiable {
        let message: Message
        let attachment: Attachment
        var id: String { attachment.id }
    }

    private var attachmentItems: [AttachmentItem] {
        loader.messages.flatMap { message in message.attachments.map { AttachmentItem(message: message, attachment: $0) } }
    }

    private var mediaItems: [AttachmentItem] {
        attachmentItems.filter { [.image, .animatedImage, .video].contains($0.attachment.mediaKind) }
    }

    private var fileItems: [AttachmentItem] {
        attachmentItems.filter { [.file, .audio].contains($0.attachment.mediaKind) }
    }

    private var mediaGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(mediaItems) { item in
                Button { open(item.message) } label: { PadServerAboutMediaTile(attachment: item.attachment) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    private var files: some View {
        ForEach(fileItems) { item in
            row { open(item.message) } label: {
                Label {
                    Text(item.attachment.filename).lineLimit(1)
                    Text("\(item.attachment.size.formatted(.byteCount(style: .file))) · \(item.message.author.displayName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: item.attachment.mediaKind == .audio ? "waveform" : "doc")
                }
            }
        }
    }

    private var messages: some View {
        ForEach(loader.messages) { message in
            row { open(message) } label: {
                PadInboxMentionCard(message: message, context: context(of: message))
            }
        }
    }

    private var threads: some View {
        ForEach(loader.threads) { post in
            row {
                leave {
                    closeDrawer()
                    model.navigate(to: guild.id, linkedChannelID: post.id, fullWidthThread: true)
                }
            } label: {
                Label {
                    Text(post.thread.name).lineLimit(2)
                    Text(post.lastActivityAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: post.thread.isLocked ? "lock.fill" : ChannelIconPresentation.forumPostSystemImage)
                }
            }
        }
    }

    private var members: some View {
        ForEach(loader.members) { member in
            row {
                leave {
                    PadLayout.forModel(model).profileRequestID = model.presentProfile(
                        for: member, in: guild.id, destination: .contextual
                    )
                }
            } label: {
                HStack(spacing: 12) {
                    AvatarView(name: member.user.displayName, url: member.guildAvatarURL ?? member.user.avatarURL, size: 36)
                    VStack(alignment: .leading) {
                        Text(member.user.displayName).lineLimit(1)
                        Text(member.user.username).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func row(action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func icon(of channel: Channel) -> String {
        ChannelIconPresentation.systemImage(for: channel, isHidden: false, rulesChannelID: guild.rulesChannelID)
    }

    private func context(of message: Message) -> MessageSearchRowContext? {
        if let channel = model.knownRootChannel(message.channelID) {
            return MessageSearchRowContext(
                channelID: channel.id, sectionTitle: channel.name, sectionSubtitle: nil,
                systemImage: icon(of: channel), showsSectionHeader: false
            )
        }
        return loader.foundChannels[message.channelID].map { thread in
            MessageSearchRowContext(
                channelID: thread.id, sectionTitle: thread.name, sectionSubtitle: nil,
                systemImage: ChannelIconPresentation.forumPostSystemImage, showsSectionHeader: false
            )
        }
    }

    private func open(_ message: Message) {
        leave {
            PadNavigationStyle.open(model, showing: message.channelID, closeDrawer)
            model.navigate(to: guild.id, channelID: message.channelID, messageID: message.id)
        }
    }

    /// The drawer closes itself only for a different channel, and a result can be in the one already open.
    private func closeDrawer() {
        withAnimation(PadNavigationStyle.drawerAnimation) { PadLayout.forModel(model).drawerIsOpen = false }
    }
}

private struct PadServerAboutChips<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                LazyHStack(spacing: 8) { content }.padding(.horizontal, 20)
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PadServerAboutChip: View {
    let title: String
    var systemImage: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage).imageScale(.small) }
                Text(title).lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .glassEffect(isSelected ? .regular.tint(PadAccent.vivid.opacity(0.5)).interactive() : .regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PadServerAboutMediaTile: View {
    let attachment: Attachment

    /// The media proxy scales images as it does video posters, so a tile never fetches the original.
    private var thumbnailURL: URL? {
        DiscordVideoPosterURL.url(
            proxyURL: attachment.proxyURL, width: attachment.width, height: attachment.height, maximumPixelDimension: 480
        ) ?? (attachment.mediaKind == .video ? nil : attachment.url)
    }

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                // A spoiler's picture is never loaded here; opening its message lets the reader reveal it.
                if attachment.isSpoiler {
                    Image(systemName: "eye.slash.fill").foregroundStyle(.secondary)
                } else if let thumbnailURL {
                    StaticRemoteImage(url: thumbnailURL, maximumPixelDimension: 480, contentMode: .fill)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if attachment.mediaKind == .video {
                    Image(systemName: "play.fill")
                        .font(.caption)
                        .frame(width: 26, height: 26)
                        .glassEffect(.regular, in: Circle())
                        .padding(6)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(attachment.isSpoiler ? "Spoiler" : attachment.description ?? attachment.filename)
    }
}
