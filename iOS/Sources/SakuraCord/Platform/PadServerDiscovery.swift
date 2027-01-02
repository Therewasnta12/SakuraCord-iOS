import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// The rail's way into server discovery, below Add Server.
struct PadServerDiscoveryRailButton: View {
    @Environment(\.serverTagCardModel) private var model
    @State private var discovery = PadServerDiscovery()

    var body: some View {
        if let model {
            Button {
                discovery = PadServerDiscovery()
                discovery.isPresented = true
            } label: {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.interfaceSystem(size: 20, weight: .medium))
                    .foregroundStyle(PadAccent.vivid)
                    .frame(width: InterfaceScale.metric(44), height: InterfaceScale.metric(44))
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: InterfaceScale.metric(13), style: .continuous))
                    .frame(
                        width: PadNavigationLayout.isTabs ? PadStripMarker.tileWidth : ChatChromeMetrics.serverRailWidth,
                        height: InterfaceScale.metric(46)
                    )
                    .contentShape(.rect)
            }
            .buttonStyle(ServerRailButtonStyle())
            .accessibilityLabel("Discover Servers")
            // A security check opens in the window beneath a sheet, so the sheet steps aside for it and returns where it was.
            .sheet(isPresented: Binding(
                get: { discovery.isPresented && model.captcha.challenge == nil },
                set: { if model.captcha.challenge == nil { discovery.isPresented = $0 } }
            )) {
                PadServerDiscoveryView(model: model, discovery: discovery)
            }
        }
    }
}

/// One visit to discovery. It outlives the sheet, which closes during a security check.
@Observable
final class PadServerDiscovery {
    var isPresented = false
    var path: [DiscoverableGuild] = []
    var query = ""
    private(set) var servers: [DiscoverableGuild] = []
    private(set) var loadedTerm: String?
    private(set) var nextOffset: Int?
    private(set) var error: String?
    private(set) var attempt = 0

    /// Discord rejects longer searches.
    var term: String { String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)) }

    func retry() {
        error = nil
        attempt += 1
    }

    func load(_ model: AppModel) async {
        let term = term
        guard term != loadedTerm else { return }
        if !term.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
        guard !Task.isCancelled else { return }
        await fetch(term, offset: 0, model: model)
    }

    func loadMore(_ model: AppModel) async {
        guard let nextOffset, let loadedTerm, loadedTerm == term else { return }
        await fetch(loadedTerm, offset: nextOffset, model: model)
    }

    private func fetch(_ term: String, offset: Int, model: AppModel) async {
        let account = model.accountSession()
        let result: Result<DiscoverableGuildPage, any Error>
        do {
            result = try await .success(account.provider.discoverableGuilds(matching: term.isEmpty ? nil : term, offset: offset))
        } catch {
            result = .failure(error)
        }
        guard model.isCurrentAccountSession(account), !Task.isCancelled, offset == 0 || loadedTerm == term else { return }
        switch result {
        case let .success(page):
            let shown = offset == 0 ? [] : servers
            let shownIDs = Set(shown.map(\.id))
            var added = page.guilds.filter { !shownIDs.contains($0.id) }
            // Ranked a page at a time: re-sorting everything would move cards already on screen. A search keeps Discord's relevance.
            if term.isEmpty { added.sort { ($0.memberCount ?? 0) > ($1.memberCount ?? 0) } }
            servers = shown + added
            let end = offset + page.guilds.count
            // Discord accepts search offsets up to 2,999.
            nextOffset = page.guilds.isEmpty || end >= min(page.total, 3000) ? nil : end
            loadedTerm = term
            error = nil
        case let .failure(failure):
            if offset == 0 {
                servers = []
                loadedTerm = nil
                nextOffset = nil
            }
            error = failure.localizedDescription
        }
    }
}

private struct PadServerDiscoveryView: View {
    private static let visibleRows = 8
    private static var spacing: CGFloat { InterfaceScale.metric(8) }

    let model: AppModel
    @Bindable var discovery: PadServerDiscovery
    @State private var isSearching = false
    @State private var visibleHeight: CGFloat = 0
    @ScaledMetric(relativeTo: .footnote) private var minimumCardHeight = 68

    private struct LoadID: Equatable {
        let term: String
        let attempt: Int
    }

    var body: some View {
        NavigationStack(path: $discovery.path) {
            ScrollView {
                if discovery.loadedTerm != nil {
                    if discovery.servers.isEmpty {
                        ContentUnavailableView.search(text: discovery.loadedTerm ?? "")
                    } else {
                        results
                    }
                } else if let error = discovery.error {
                    ContentUnavailableView {
                        Label("Couldn’t Load Servers", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") { discovery.retry() }
                    }
                } else {
                    placeholders
                }
            }
            // The search keyboard also shrinks this area, which must not resize the cards.
            .onScrollGeometryChange(for: CGFloat.self) {
                $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom
            } action: { _, height in
                if !isSearching { visibleHeight = height }
            }
            .scrollDismissesKeyboard(.immediately)
            .padThemedPage()
            .navigationTitle("Discover Servers")
            .navigationSubtitle(discovery.term.isEmpty ? "Popular" : "Search Results")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $discovery.query, isPresented: $isSearching,
                placement: .navigationBarDrawer(displayMode: .always), prompt: "Search servers"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { discovery.isPresented = false } }
            }
            .navigationDestination(for: DiscoverableGuild.self) { server in
                PadServerPreview(model: model, server: server) { discovery.isPresented = false }
            }
            .task(id: LoadID(term: discovery.term, attempt: discovery.attempt)) { await discovery.load(model) }
        }
        .tint(PadAccent.vivid)
    }

    private var cardHeight: CGFloat {
        let rows = CGFloat(Self.visibleRows)
        return max(InterfaceScale.metric(minimumCardHeight), (visibleHeight - Self.spacing * (rows + 1)) / rows)
    }

    private func grid(@ViewBuilder _ cards: () -> some View) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: 2), spacing: Self.spacing, content: cards)
            .padding(.horizontal, InterfaceScale.metric(12))
            .padding(.vertical, Self.spacing)
    }

    @ViewBuilder private var results: some View {
        // Rendered together for smooth scrolling; no spacing, so neighbouring cards don't melt into each other.
        GlassEffectContainer(spacing: 0) {
            grid {
                ForEach(discovery.servers) { server in
                    NavigationLink(value: server) {
                        PadServerDiscoveryCard(server: server, isJoined: model.serverRailGuildsByID[server.id] != nil)
                            .frame(height: cardHeight)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .opacity(discovery.term == discovery.loadedTerm ? 1 : 0.5)
        if discovery.nextOffset != nil {
            Group {
                if discovery.error != nil {
                    Button("Try Again") { discovery.retry() }
                } else {
                    ProgressView()
                        .task(id: discovery.servers.count) { await discovery.loadMore(model) }
                }
            }
            .padding(.bottom, InterfaceScale.metric(20))
        }
    }

    private var placeholders: some View {
        SkeletonShimmerTimeline {
            grid {
                ForEach(0 ..< Self.visibleRows * 2, id: \.self) { _ in
                    let shape = RoundedRectangle(cornerRadius: PadServerDiscoveryCard.cornerRadius, style: .continuous)
                    shape.fill(Color(nsColor: SkeletonShimmerStyle.baseColor()))
                        .skeletonShimmer(mask: shape)
                        .frame(height: cardHeight)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading servers")
    }
}

private struct PadServerDiscoveryCard: View {
    static var cornerRadius: CGFloat { InterfaceScale.metric(16) }

    let server: DiscoverableGuild
    let isJoined: Bool

    var body: some View {
        HStack(spacing: InterfaceScale.metric(9)) {
            GuildIconView(
                name: server.name, iconURL: server.iconURL, size: InterfaceScale.metric(48),
                cornerRadius: InterfaceScale.metric(14), animates: false
            )
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(server.name).font(.interface(.footnote).weight(.semibold))
                if let description = server.description, !description.isEmpty {
                    Text(description).font(.interface(.caption2)).foregroundStyle(.secondary)
                }
                HStack(spacing: InterfaceScale.metric(3)) {
                    if isJoined {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(PadAccent.vivid).accessibilityLabel("Joined")
                    }
                    if let count = server.memberCount {
                        Label(count.formatted(.number.notation(.compactName)), systemImage: "person.2.fill")
                            .labelIconToTitleSpacing(InterfaceScale.metric(3))
                            .accessibilityLabel("\(count.formatted()) members")
                    }
                }
                .font(.interface(.caption2).weight(.medium))
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, InterfaceScale.metric(9))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A server's public profile, sharing the server tag card's loading and join rules.
private struct PadServerPreview: View {
    let model: AppModel
    let server: DiscoverableGuild
    let close: () -> Void

    var body: some View {
        let entry = model.serverTagCards.entries[server.id]
        ScrollView {
            VStack(spacing: InterfaceScale.metric(18)) {
                GuildIconView(
                    name: server.name, iconURL: server.iconURL, size: InterfaceScale.metric(112),
                    cornerRadius: InterfaceScale.metric(32)
                )
                .accessibilityHidden(true)
                HStack(spacing: InterfaceScale.metric(6)) {
                    Text(server.name).font(.interface(.title2).weight(.bold)).accessibilityAddTraits(.isHeader)
                    if let profile = entry?.profile { ServerTagStatusBadge(profile: profile) }
                }
                if let description = entry?.profile?.description ?? server.description, !description.isEmpty {
                    Text(description).font(.interface(.body)).foregroundStyle(.secondary)
                }
                if let traits = entry?.profile?.traits, !traits.isEmpty {
                    Text(traits.map(\.label).joined(separator: " · "))
                        .font(.interface(.callout).weight(.medium)).foregroundStyle(PadAccent.vivid)
                }
                details(entry?.profile)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(InterfaceScale.metric(20))
        }
        .safeAreaInset(edge: .bottom) { footer(entry) }
        .padThemedPage()
        .navigationBarTitleDisplayMode(.inline)
        .task { model.loadServerTagCard(server.id) }
    }

    private func details(_ profile: GuildProfile?) -> some View {
        VStack(spacing: InterfaceScale.metric(12)) {
            if let count = profile?.memberCount ?? server.memberCount {
                LabeledContent("Members", value: count.formatted())
            }
            if let count = profile?.onlineCount ?? server.onlineCount {
                LabeledContent("Online", value: count.formatted())
            }
            if let profile {
                LabeledContent("Community Server", value: profile.features.contains("COMMUNITY") ? "Yes" : "No")
            }
            LabeledContent("Created", value: server.id.createdAt.formatted(date: .abbreviated, time: .omitted))
        }
        .font(.interface(.body))
        .padding(InterfaceScale.metric(16))
        .glassEffect(.regular, in: .rect(cornerRadius: InterfaceScale.metric(20), style: .continuous))
    }

    private func footer(_ entry: ServerTagCardStore.Entry?) -> some View {
        VStack(spacing: InterfaceScale.metric(8)) {
            switch entry?.content {
            case let .loaded(profile):
                if let error = entry?.actionError { Text(error).foregroundStyle(.red) }
                if let action = model.serverTagCardAction(for: profile) {
                    let isJoining = model.serverInvites.joining.contains(server.id)
                    button(action == .join ? "Join Server" : "Go to Server", isBusy: isJoining) {
                        model.startAccountChildTask(account: model.accountSession()) { model, _ in
                            if await model.activateServerTagCard(server.id) { close() }
                        }
                    }
                } else {
                    Text("This server isn’t open to everyone. You need an invite or its approval to join.").foregroundStyle(.secondary)
                }
            case .restricted:
                Text("This server is private. You need an invite to join.").foregroundStyle(.secondary)
            case let .failed(error):
                Text(error).foregroundStyle(.secondary)
                button("Try Again", isBusy: entry?.isLoading == true) { model.loadServerTagCard(server.id) }
            case nil:
                button("Join Server", isBusy: true) {}
            }
        }
        .font(.interface(.callout))
        .multilineTextAlignment(.center)
        .padding(.horizontal, InterfaceScale.metric(20))
        .padding(.bottom, InterfaceScale.metric(8))
    }

    private func button(_ title: LocalizedStringKey, isBusy: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { ProgressView() } }
                .font(.interface(.headline))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(isBusy)
    }
}
