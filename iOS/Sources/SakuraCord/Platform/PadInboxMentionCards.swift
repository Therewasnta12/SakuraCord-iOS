@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// On a phone, each mention is a glass tile you can swipe, in place of the Mac's message timeline.
struct PadInboxMentionCards: View {
    let model: AppModel

    var body: some View {
        let inbox = model.inbox
        // Rows already carry each mention's channel and server names.
        let contexts = Dictionary(inbox.rows.compactMap { row in row.searchContext.map { (row.message.id, $0) } }) { first, _ in first }
        List {
            ForEach(inbox.visibleMentions) { message in
                Button { model.navigateToInboxResult(message) } label: {
                    PadInboxMentionCard(message: message, context: contexts[message.id])
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
                }
                .buttonStyle(.plain)
                // The glass is the tile, so the row draws nothing of its own.
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .opacity(inbox.dismissingIDs.contains(message.id) ? 0.4 : 1)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("Mark Read", systemImage: "checkmark") { model.dismissInboxMention(message) }
                        .tint(.accentColor)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button("Jump", systemImage: "arrow.up.right") { model.navigateToInboxResult(message) }
                        .tint(.indigo)
                }
                .onAppear { if message.id == inbox.visibleMentions.last?.id { model.loadMoreInbox() } }
            }
            if inbox.hasMoreMentions {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { model.reloadInbox() }
        .animation(.snappy, value: inbox.visibleMentions.map(\.id))
    }
}

struct PadInboxMentionCard: View {
    let message: Message
    let context: MessageSearchRowContext?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(name: message.author.displayName, url: message.author.avatarURL, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(message.author.displayName).font(.headline).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(message.timestamp, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let context {
                    Label(
                        [context.sectionTitle, context.sectionSubtitle].compactMap(\.self).joined(separator: " · "),
                        systemImage: context.systemImage
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Text(NotificationContentPresentation.previewText(message: message, mentionLabel: nil))
                    .font(.subheadline)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
