import SakuraCordModels
import SwiftUI

/// Whether the sidebar header's search field is open; the title steps aside for it.
@MainActor @Observable
final class PadDirectMessageSearchState {
    static let shared = PadDirectMessageSearchState()
    var isActive = false
    /// The Tabs server list's own search, which would otherwise lift the tab bar into the keyboard.
    var isSearchingServers = false
}

/// The sidebar header's search: a glass button that grows into a field, finding conversations
/// and friends on Messages, or channels in a server, by name without leaving the list.
struct PadDirectMessageSearch: View {
    let model: AppModel
    /// Set where only conversations belong, whichever server is still selected.
    var messagesOnly = false
    @State private var query = ""
    @FocusState private var isFocused: Bool
    @Namespace private var glass
    private var state: PadDirectMessageSearchState { .shared }
    private var searchesMessages: Bool { messagesOnly || model.selectedGuildID == nil }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if state.isActive {
                    field
                    Button("Cancel", action: close)
                        .font(.body.weight(.medium))
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    Button(action: open) {
                        Image(systemName: "magnifyingglass")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .glassEffectID("search", in: glass)
                    .accessibilityLabel(searchesMessages ? "Search Messages" : "Search Channels")
                }
            }
        }
        .frame(maxWidth: state.isActive ? .infinity : nil)
        .padding(.trailing, state.isActive ? 12 : 0)
        .overlay(alignment: .topLeading) {
            if state.isActive, !results.isEmpty {
                resultsPanel
                    // The field's row is inset from the edge on the Tabs pages, and the results end with it.
                    .padding(.trailing, PadNavigationLayout.isTabs ? 12 : 0)
                    .offset(y: 52)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .onChange(of: model.selectedGuildID) { if state.isActive { close() } }
        .onDisappear { state.isActive = false }
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $query)
                .focused($isFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { results.first.map(activate) }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .glassEffect(.regular.interactive(), in: Capsule())
        .glassEffectID("search", in: glass)
    }

    private var resultsPanel: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(results) { result in
                    Button { activate(result) } label: {
                        HStack(spacing: 12) {
                            if let symbol = result.symbol {
                                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 32, height: 32)
                            } else {
                                AvatarView(name: result.name, url: result.avatarURL, size: 32)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(result.name).lineLimit(1)
                                Text(result.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxHeight: 360)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
        // The Tabs pages have glass cards under these results, whose text would read through them.
        .background { if PadNavigationLayout.isTabs { RoundedRectangle(cornerRadius: 24).fill(.thickMaterial) } }
    }

    private struct Result: Identifiable {
        enum Target { case channel(ChannelID), friend(User) }
        let id: String
        let name: String
        let detail: String
        var avatarURL: URL?
        var symbol: String?
        let target: Target
    }

    private var results: [Result] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return [] }
        if !searchesMessages {
            return model.visibleChannels.filter { $0.name.localizedStandardContains(needle) }.prefix(20).map { channel in
                let symbol = switch channel.kind {
                case .voice: "speaker.wave.2"
                case .forum: "bubble.left.and.text.bubble.right"
                case .announcement: "megaphone"
                default: "number"
                }
                return Result(id: "c\(channel.id)", name: channel.name, detail: channel.category ?? "Channel", symbol: symbol, target: .channel(channel.id))
            }
        }
        let conversations = DirectMessageInboxPolicy.conversations(
            in: model.snapshot?.channels ?? [], pinnedChannelIDs: model.pinnedDirectMessageIDs
        ).filter { $0.name.localizedStandardContains(needle) }
        let dmUserIDs = Set(conversations.compactMap { $0.kind == .directMessage ? $0.recipients.first?.id : nil })
        let friends = model.friendUserIDs.compactMap(model.friends.row(for:))
            .filter { !dmUserIDs.contains($0.id) && ($0.name.localizedStandardContains(needle) || $0.user.username.localizedStandardContains(needle)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return conversations.prefix(20).map { channel in
            Result(
                id: "c\(channel.id)", name: channel.name,
                detail: channel.kind == .groupDirectMessage ? "Group · \(channel.recipients.count + 1) members" : "Direct Message",
                avatarURL: channel.iconURL ?? (channel.kind == .directMessage ? channel.recipients.first?.avatarURL : nil),
                target: .channel(channel.id)
            )
        } + friends.prefix(20).map { row in
            Result(id: "f\(row.id)", name: row.name, detail: "Friend · @\(row.user.username)", avatarURL: row.user.avatarURL, target: .friend(row.user))
        }
    }

    private func open() {
        withAnimation(.smooth(duration: 0.35)) { state.isActive = true }
        isFocused = true
    }

    private func close() {
        isFocused = false
        withAnimation(.smooth(duration: 0.3)) {
            state.isActive = false
            query = ""
        }
    }

    private func activate(_ result: Result) {
        switch result.target {
        case .channel(let id): model.navigate(to: id)
        case .friend(let user): model.openDirectMessage(with: user)
        }
        close()
    }
}

/// The last line previewed for each direct message, kept on the device so it survives a restart.
enum PadDMPreviews {
    static func line(for channelID: ChannelID, accountID: String) -> String? {
        UserDefaults.standard.dictionary(forKey: key(accountID))?[channelID.description] as? String
    }

    static func save(_ line: String?, for channelID: ChannelID, accountID: String) {
        var lines = UserDefaults.standard.dictionary(forKey: key(accountID)) as? [String: String] ?? [:]
        guard lines[channelID.description] != line else { return }
        lines[channelID.description] = line
        UserDefaults.standard.set(lines, forKey: key(accountID))
    }

    static func remove(accountID: String) {
        UserDefaults.standard.removeObject(forKey: key(accountID))
    }

    private static func key(_ accountID: String) -> String { "pad.dmPreviews.\(accountID)" }
}
