@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// A scheduled event's details as a bottom sheet; the Mac's version is a fixed-size dialog.
struct InboxEventDetailsView: View {
    let event: InboxScheduledEvent
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let event = model.inbox.selectedEvent ?? self.event
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        if event.status == 2 { Text(event.startText).font(.subheadline.bold()).foregroundStyle(.green) }
                        Text(event.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Label(dateText(for: event), systemImage: "calendar")
                        if let location = event.location { Label(location, systemImage: "mappin.and.ellipse") }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    if let description = event.description, !description.isEmpty {
                        CustomEmojiRichText(
                            model: model,
                            content: description,
                            emojiSize: InterfaceScale.metric(22),
                            baseFontSize: InterfaceScale.fontSize(16),
                            foregroundColor: .labelColor,
                            mentionPresentation: MessageMentionResolver(model: model).presentation,
                            onMentionClick: { mention, _ in
                                // These navigate behind the sheet; a user or role opens over it.
                                switch mention.target {
                                case .channel, .linkedChannel, .message, .guildNavigation: close()
                                default: break
                                }
                            }
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) { actions(for: event) }
            .padThemedPage()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let guild = model.presentationGuild(event.guildID) {
                    ToolbarItem(placement: .principal) {
                        HStack(spacing: 8) {
                            GuildIconView(name: guild.name, iconURL: guild.iconURL, size: 24, cornerRadius: 7)
                            Text(guild.name).font(.headline).lineLimit(1)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func dateText(for event: InboxScheduledEvent) -> String {
        guard let endTime = event.endTime, endTime > event.startTime else {
            return event.startTime.formatted(date: .complete, time: .shortened)
        }
        return (event.startTime..<endTime).formatted(date: .complete, time: .shortened)
    }

    private func actions(for event: InboxScheduledEvent) -> some View {
        HStack(spacing: 10) {
            if let channelID = event.channelID {
                Button {
                    close()
                    model.navigate(to: event.guildID, linkedChannelID: channelID)
                } label: {
                    Text("Open Channel").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
            Button {
                model.setInboxEventInterest(!event.isInterested, event: event)
            } label: {
                Label(event.isInterested ? "Remove Interest" : "Interested", systemImage: event.isInterested ? "star.fill" : "star")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
        }
        .controlSize(.large)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private func close() {
        dismiss()
        model.dismissInbox()
    }
}
