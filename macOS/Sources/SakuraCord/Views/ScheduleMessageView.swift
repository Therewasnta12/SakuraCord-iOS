import SakuraCordModels
import SwiftUI

/// Picks a send time for the composer's text and lists the account's scheduled
/// messages. Discord sends no Gateway event for them, so the list is read when shown.
struct ScheduleMessageView: View {
    let model: AppModel
    let destination: MessageComposerDestination
    @Environment(\.windowModalContext) private var dismiss
    @State private var sendAt = ScheduledMessagePolicy.earliestSendDate().addingTimeInterval(60)
    @State private var messages: [ScheduledMessage] = []
    @State private var isWorking = false
    @State private var error: String?

    private var draft: String {
        (destination == .channel ? model.draft : model.threadDraft).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(12)) {
            Text("Schedule Message").font(.headline)
            DatePicker("Send at", selection: $sendAt,
                       in: ScheduledMessagePolicy.earliestSendDate()...ScheduledMessagePolicy.latestSendDate())
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            if !messages.isEmpty {
                Divider()
                Text("Scheduled").font(.subheadline.weight(.semibold))
                ScrollView {
                    VStack(alignment: .leading, spacing: InterfaceScale.metric(8)) {
                        ForEach(messages) { row($0) }
                    }
                }
                .frame(maxHeight: InterfaceScale.metric(220))
            }
            HStack {
                ModalGlassButton(symbol: "xmark", label: "Cancel") { dismiss?() }
                ModalGlassButton(symbol: "clock", label: "Schedule", primary: true, isLoading: isWorking, action: schedule)
                    .disabled(draft.isEmpty || isWorking)
            }
        }
        .padding(InterfaceScale.metric(20))
        .task { await perform { messages = try await model.provider.scheduledMessages() } }
    }

    private func row(_ message: ScheduledMessage) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(message.content.isEmpty ? "\(message.attachmentCount) attachment(s)" : message.content).lineLimit(2)
                HStack(spacing: InterfaceScale.metric(4)) {
                    if let name = model.snapshot?.channels.first(where: { $0.id == message.channelID })?.name {
                        Text("#\(name) ·")
                    }
                    Text(message.sendAt, format: .dateTime)
                }
                .font(.caption).foregroundStyle(.secondary)
                // Discord keeps a message it could not send, with the reason, until it is cancelled.
                if message.state != .scheduled {
                    Label(failureReason(message.state), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.red)
                }
            }
            Spacer()
            Button("Send Now") {
                Task { await perform { try await model.provider.sendScheduledMessageNow(message.id); remove(message) } }
            }
            Button("Cancel", role: .destructive) {
                Task { await perform { try await model.provider.cancelScheduledMessage(message.id); remove(message) } }
            }
        }
        .disabled(isWorking)
    }

    private func failureReason(_ state: ScheduledMessage.State) -> String {
        switch state {
        case .scheduled: ""
        case .disabled: "Scheduling is turned off for this account"
        case .userNotFound, .userCannotSchedule: "This account can't send it"
        case .channelNotFound: "The channel no longer exists"
        case .sendFailed: "Discord couldn't send it"
        }
    }

    private func remove(_ message: ScheduledMessage) {
        messages.removeAll { $0.id == message.id }
    }

    private func schedule() {
        guard let channelID = model.composerSendChannelID(in: destination) else { return }
        let content = draft
        let replyTo = (destination == .channel ? model.replyingTo : model.threadReplyingTo)?.id
        Task {
            await perform {
                _ = try await model.provider.scheduleMessage(content, in: channelID, replyTo: replyTo, at: sendAt)
                if destination == .channel { model.updateDraft("") } else { model.updateThreadDraft("") }
                model.cancelReply(in: destination)
                dismiss?()
            }
        }
    }

    private func perform(_ work: () async throws -> Void) async {
        isWorking = true
        error = nil
        do { try await work() } catch { self.error = error.localizedDescription }
        isWorking = false
    }
}
