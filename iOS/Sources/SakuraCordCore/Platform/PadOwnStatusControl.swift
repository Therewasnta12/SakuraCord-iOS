import SakuraCordModels
import SwiftUI

/// On a phone your own profile card edits your custom status in place; Settings › Profile is no longer the only way in.
struct PadOwnStatusControl: View {
    let member: Member
    let surfaceColor: Color
    let width: CGFloat
    let isExpandedProfile: Bool
    @Environment(\.serverTagCardModel) private var model
    @State private var isEditing = false
    /// The saved status shows at once; the card's member catches up when the change arrives back.
    @State private var optimistic: ProfileCustomStatus??
    @State private var errorMessage: String?

    private var current: ProfileCustomStatus? {
        if let optimistic { return optimistic }
        if let model, model.profileCustomStatusUserID == member.id { return model.profileCustomStatus }
        return member.customStatus.flatMap { $0.isEmpty ? nil : ProfileCustomStatus(text: $0) }
    }

    var body: some View {
        if let model, model.snapshot?.currentUser.id == member.id {
            Button { isEditing = true } label: {
                ProfileStatusBubble(
                    text: current?.displayText ?? String(localized: "Add Status", bundle: #bundle),
                    surfaceColor: surfaceColor, width: width,
                    keepsExpanded: isEditing, isExpandedProfile: isExpandedProfile
                )
                .opacity(current == nil ? 0.7 : 1)
                // The bubble's selectable text view would otherwise swallow taps on the words.
                .allowsHitTesting(false)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(current == nil ? "Add custom status" : "Edit custom status")
            .sheet(isPresented: $isEditing) {
                PadStatusEditorSheet(model: model, initial: current, save: save)
            }
            .alert("Couldn’t update status", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        } else if let text = member.customStatus, !text.isEmpty {
            ProfileStatusBubble(text: text, surfaceColor: surfaceColor, width: width, isExpandedProfile: isExpandedProfile)
        }
    }

    private func save(_ status: ProfileCustomStatus?) {
        guard let model, status != current else { return }
        let previous = current
        let userID = member.id
        optimistic = .some(status)
        model.consumeProfileCustomStatusChanged(userID: userID, status: status)
        Task {
            do {
                let saved = try await model.provider.updateProfileCustomStatus(status)
                model.consumeProfileCustomStatusChanged(userID: userID, status: saved)
                optimistic = .some(saved)
            } catch {
                model.consumeProfileCustomStatusChanged(userID: userID, status: previous)
                optimistic = .some(previous)
                errorMessage = error.localizedDescription
            }
        }
    }
}

private enum PadStatusClearAfter: CaseIterable, Hashable {
    case never, halfHour, hour, fourHours, today

    var label: LocalizedStringKey {
        switch self {
        case .never: "Don’t clear"
        case .halfHour: "30 minutes"
        case .hour: "1 hour"
        case .fourHours: "4 hours"
        case .today: "Today"
        }
    }

    func expiry(from now: Date) -> Date? {
        switch self {
        case .never: nil
        case .halfHour: now.addingTimeInterval(1800)
        case .hour: now.addingTimeInterval(3600)
        case .fourHours: now.addingTimeInterval(14400)
        case .today: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))
        }
    }
}

private struct PadStatusEditorSheet: View {
    let model: AppModel
    let initial: ProfileCustomStatus?
    let save: (ProfileCustomStatus?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var status: ProfileCustomStatus
    /// nil keeps an existing status's own expiry; any choice restarts the clock on save.
    @State private var clearAfter: PadStatusClearAfter?
    @State private var showsEmojiPicker = false
    @State private var nitroNotice = false
    @FocusState private var isTextFocused: Bool
    private static let characterLimit = 128

    init(model: AppModel, initial: ProfileCustomStatus?, save: @escaping (ProfileCustomStatus?) -> Void) {
        self.model = model
        self.initial = initial
        self.save = save
        _status = State(initialValue: initial ?? ProfileCustomStatus(text: ""))
        _clearAfter = State(initialValue: initial == nil ? .today : initial?.expiresAt == nil ? .never : nil)
    }

    private var isEmpty: Bool { status.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && status.emojiName == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 4) {
                    VStack(alignment: .leading, spacing: 20) {
                        inputRow
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26))
                        let remaining = Self.characterLimit - status.text.utf16.count
                        if remaining <= 20 { footnote("\(remaining) characters left") }

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Clear after").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                                ForEach(PadStatusClearAfter.allCases, id: \.self, content: clearAfterChip)
                            }
                            if clearAfter == nil, let date = initial?.expiresAt {
                                footnote("Clears \(date.formatted(date: .omitted, time: .shortened))")
                            }
                        }

                        if initial != nil {
                            Button(role: .destructive) {
                                save(nil)
                                dismiss()
                            } label: {
                                Label("Clear Status", systemImage: "trash")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.red)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Capsule())
                        }
                    }
                }
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .padThemedPage()
            .navigationTitle("Set Status")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        var result = status
                        result.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let clearAfter { result.expiresAt = clearAfter.expiry(from: .now) }
                        save(isEmpty ? nil : result)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { isTextFocused = true }
        .sheet(isPresented: $showsEmojiPicker) {
            EmojiPickerView(model: model, useCase: .customStatus, dismiss: { showsEmojiPicker = false }, select: selectEmoji)
                .padding(.top, 16)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Custom status emojis require Nitro.", isPresented: $nitroNotice) {
            Button("OK", role: .cancel) {}
        }
    }

    private func footnote(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
    }

    private func clearAfterChip(_ option: PadStatusClearAfter) -> some View {
        let isSelected = clearAfter == option
        return Button { clearAfter = option } label: {
            Text(option.label)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(isSelected ? .regular.tint(SakuraCordAccentColor.color).interactive() : .regular.interactive(), in: Capsule())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var inputRow: some View {
        HStack(spacing: 12) {
            Button { showsEmojiPicker = true } label: {
                emojiLabel.frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Status emoji: \(status.emojiName ?? String(localized: "not set", bundle: #bundle))")

            TextField("What’s happening?", text: $status.text, axis: .vertical)
                .lineLimit(1 ... 3)
                .focused($isTextFocused)
                .onChange(of: status.text) { _, _ in
                    while status.text.utf16.count > Self.characterLimit { status.text.removeLast() }
                }

            if !isEmpty {
                Button {
                    status.text = ""
                    status.emojiID = nil
                    status.emojiName = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear text")
            }
        }
    }

    @ViewBuilder private var emojiLabel: some View {
        if let id = status.emojiID, let url = URL(string: "https://cdn.discordapp.com/emojis/\(id).webp?size=64&animated=false") {
            AnimatedRemoteImage(url: url, animates: false, maximumPixelDimension: 64).frame(width: 26, height: 26)
        } else if let emoji = status.emojiName {
            Text(emoji).font(.system(size: 24))
        } else {
            Image(systemName: "face.smiling").font(.system(size: 22)).foregroundStyle(.secondary)
        }
    }

    private func selectEmoji(_ activation: EmojiPickerActivation) {
        switch activation.selection {
        case let .native(value):
            status.emojiID = nil
            status.emojiName = value
        case let .custom(emoji):
            guard (model.snapshot?.currentUser.premiumType ?? 0) > 0 else {
                showsEmojiPicker = false
                nitroNotice = true
                return
            }
            status.emojiID = emoji.id
            status.emojiName = emoji.name
        }
        showsEmojiPicker = false
    }
}
