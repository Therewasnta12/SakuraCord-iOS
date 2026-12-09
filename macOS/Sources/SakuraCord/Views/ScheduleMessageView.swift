import SakuraCordModels
import SwiftUI

extension AppModel {
    /// Hands the composer's draft and reply to Discord to send at `date`, then clears them.
    func scheduleComposerDraft(in destination: MessageComposerDestination, at date: Date) async throws {
        guard let channelID = composerSendChannelID(in: destination) else { return }
        let content = (destination == .channel ? draft : threadDraft).trimmingCharacters(in: .whitespacesAndNewlines)
        let replyTo = (destination == .channel ? replyingTo : threadReplyingTo)?.id
        _ = try await provider.scheduleMessage(content, in: channelID, replyTo: replyTo, at: date)
        if destination == .channel { updateDraft("") } else { updateThreadDraft("") }
        cancelReply(in: destination)
    }
}

extension View {
    /// Swaps the composer's action list for the schedule presets, inside the same popover.
    func composerSchedulePage(
        isPresented: Bool,
        model: AppModel,
        destination: MessageComposerDestination,
        custom: @escaping () -> Void,
        done: @escaping () -> Void
    ) -> some View {
        let spring = Animation.spring(duration: 0.35, bounce: 0.15)
        return Group {
            if isPresented {
                SchedulePresetMenu(model: model, destination: destination, custom: custom, done: done)
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            } else {
                self.transition(.asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .leading)).combined(with: .opacity))
            }
        }
        .animation(spring, value: isPresented)
    }
}

/// Tomorrow morning, tomorrow afternoon and next Monday, or a custom time.
private struct SchedulePresetMenu: View {
    let model: AppModel
    let destination: MessageComposerDestination
    let custom: () -> Void
    let done: () -> Void
    @State private var isWorking = false

    private struct Preset: Identifiable {
        let symbol: String
        let title: String
        let date: Date
        var id: Date { date }
    }

    private var presets: [Preset] {
        let calendar = Calendar.current
        let now = Date.now
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        func at(_ hour: Int, on day: Date) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day }
        let time = { (date: Date) in date.formatted(date: .omitted, time: .shortened) }
        let morning = at(9, on: tomorrow)
        let afternoon = at(13, on: tomorrow)
        var result = [
            Preset(symbol: "sun.horizon", title: "Tomorrow at \(time(morning))", date: morning),
            Preset(symbol: "sun.max", title: "Tomorrow at \(time(afternoon))", date: afternoon),
        ]
        // On a Sunday, Monday morning is tomorrow morning.
        if let monday = calendar.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 2), matchingPolicy: .nextTime),
           monday != morning {
            result.append(Preset(symbol: "calendar", title: "\(monday.formatted(.dateTime.weekday(.wide))) at \(time(monday))", date: monday))
        }
        return result.filter { $0.date <= ScheduledMessagePolicy.latestSendDate(now: now) }
    }

    private var hasDraft: Bool {
        !(destination == .channel ? model.draft : model.threadDraft).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(4)) {
            Text("Schedule Message")
                .font(.interface(.headline).weight(.bold))
                .padding(.horizontal, InterfaceScale.metric(8))
                .padding(.vertical, InterfaceScale.metric(6))
            ForEach(presets) { preset in
                Button { schedule(at: preset.date) } label: {
                    Label(preset.title, systemImage: preset.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(InterfaceScale.metric(8))
                }
                .disabled(!hasDraft || isWorking)
            }
            Button(action: custom) {
                Label("Custom…", systemImage: "calendar.badge.plus")
                    .frame(maxWidth: .infinity, alignment: .leading).padding(InterfaceScale.metric(8))
            }
        }
        .labelStyle(ComposerActionLabelStyle())
        .buttonStyle(PopoverRowButtonStyle())
        .padding(InterfaceScale.metric(6))
        .frame(width: InterfaceScale.metric(250))
    }

    private func schedule(at date: Date) {
        isWorking = true
        Task {
            do {
                try await model.scheduleComposerDraft(in: destination, at: date)
                done()
            } catch {
                model.errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// Picks a day and a time for the composer's text and lists the account's scheduled
/// messages. Discord sends no Gateway event for them, so the list is read when shown.
struct ScheduleMessageView: View {
    let model: AppModel
    let destination: MessageComposerDestination
    @Environment(\.windowModalContext) private var dismiss
    @State private var sendAt = ScheduleMessageView.initialSendDate()
    @State private var messages: [ScheduledMessage] = []
    @State private var isWorking = false
    @State private var error: String?

    private static let step: TimeInterval = 15 * 60
    private let spring = Animation.spring(duration: 0.3, bounce: 0.2)

    private var draft: String {
        (destination == .channel ? model.draft : model.threadDraft).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Today through the last day Discord accepts.
    private var days: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let last = calendar.startOfDay(for: ScheduledMessagePolicy.latestSendDate())
        let count = (calendar.dateComponents([.day], from: today, to: last).day ?? 0) + 1
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(16)) {
            Text("Schedule Message")
                .font(.interface(.title2).weight(.bold))
            dayPicker
            timeStepper
            Label("Sends \(sendAt.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute()))", systemImage: "paperplane")
                .font(.interface(.body))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
            if let error { Text(error).foregroundStyle(.red).font(.interface(.caption)) }
            if !messages.isEmpty { scheduledList }
            HStack {
                ModalGlassButton(symbol: "xmark", label: "Cancel") { dismiss?() }
                Spacer()
                ModalGlassButton(symbol: "calendar.badge.clock", label: "Schedule", primary: true, isLoading: isWorking, action: schedule)
                    .disabled(draft.isEmpty || isWorking)
            }
        }
        .padding(InterfaceScale.metric(24))
        .task { await perform { messages = try await model.provider.scheduledMessages() } }
    }

    private var dayPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: InterfaceScale.metric(8)) {
                HStack(spacing: InterfaceScale.metric(8)) {
                    ForEach(days, id: \.self) { day in
                        let isSelected = Calendar.current.isDate(day, inSameDayAs: sendAt)
                        Button { select(day) } label: {
                            VStack(spacing: InterfaceScale.metric(2)) {
                                Text(day, format: .dateTime.weekday(.abbreviated))
                                    .font(.interface(.subheadline))
                                    .foregroundStyle(isSelected ? .white : .secondary)
                                Text(day, format: .dateTime.day())
                                    .font(.interface(.title3).weight(.bold))
                                    .foregroundStyle(isSelected ? .white : .primary)
                            }
                            .frame(width: InterfaceScale.metric(52), height: InterfaceScale.metric(64))
                            .contentShape(RoundedRectangle(cornerRadius: InterfaceScale.metric(22)))
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isSelected ? .regular.tint(SakuraCordAccentColor.color).interactive() : .regular.interactive(),
                            in: RoundedRectangle(cornerRadius: InterfaceScale.metric(22))
                        )
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, InterfaceScale.metric(2))
            }
        }
    }

    private var timeStepper: some View {
        GlassEffectContainer {
            HStack {
                stepButton(symbol: "chevron.left", label: "Earlier", by: -Self.step)
                Spacer()
                Text(sendAt, format: .dateTime.hour().minute())
                    .font(.system(size: InterfaceScale.metric(56), weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText(value: sendAt.timeIntervalSinceReferenceDate))
                    .accessibilityLabel("Time")
                    .accessibilityValue(Text(sendAt, format: .dateTime.hour().minute()))
                    .accessibilityAdjustableAction { direction in
                        move(by: direction == .increment ? Self.step : -Self.step)
                    }
                Spacer()
                stepButton(symbol: "chevron.right", label: "Later", by: Self.step)
            }
            .padding(InterfaceScale.metric(10))
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    private func stepButton(symbol: String, label: String, by interval: TimeInterval) -> some View {
        Button { move(by: interval) } label: {
            Image(systemName: symbol)
                .font(.interface(.title3).weight(.semibold))
                .frame(width: InterfaceScale.metric(64), height: InterfaceScale.metric(64))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .glassEffect(.regular.interactive(), in: Circle())
        .disabled(clamped(sendAt.addingTimeInterval(interval)) == sendAt)
        .accessibilityLabel(label)
    }

    private var scheduledList: some View {
        VStack(alignment: .leading, spacing: InterfaceScale.metric(8)) {
            Divider()
            Text("Scheduled").font(.interface(.subheadline).weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: InterfaceScale.metric(8)) {
                    ForEach(messages) { row($0) }
                }
            }
            .frame(maxHeight: InterfaceScale.metric(220))
        }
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

    /// The first whole hour Discord accepts, as in the official client.
    private static func initialSendDate() -> Date {
        let earliest = ScheduledMessagePolicy.earliestSendDate()
        let calendar = Calendar.current
        return calendar.nextDate(after: earliest, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? earliest
    }

    /// Keeps a time inside Discord's window, on a whole step.
    private func clamped(_ date: Date) -> Date {
        let earliest = ScheduledMessagePolicy.earliestSendDate()
        let latest = ScheduledMessagePolicy.latestSendDate()
        let first = Date(timeIntervalSinceReferenceDate: (earliest.timeIntervalSinceReferenceDate / Self.step).rounded(.up) * Self.step)
        let last = Date(timeIntervalSinceReferenceDate: (latest.timeIntervalSinceReferenceDate / Self.step).rounded(.down) * Self.step)
        return min(max(date, first), last)
    }

    private func move(by interval: TimeInterval) {
        withAnimation(spring) { sendAt = clamped(sendAt.addingTimeInterval(interval)) }
    }

    /// Keeps the time of day on the new day, moved into the window if that day starts or ends it.
    private func select(_ day: Date) {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: sendAt)
        let date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day) ?? day
        withAnimation(spring) { sendAt = clamped(date) }
    }

    private func remove(_ message: ScheduledMessage) {
        messages.removeAll { $0.id == message.id }
    }

    private func schedule() {
        Task {
            await perform {
                try await model.scheduleComposerDraft(in: destination, at: sendAt)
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
