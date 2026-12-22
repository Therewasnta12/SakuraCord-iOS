import DiscordProtocol
import SakuraCordModels
import SwiftUI

/// The entry to the typing indicator editor, which Discord limits to Nitro.
struct TypingStyleSettingsSection: View {
    let model: AppModel
    @State private var isEditing = false

    /// Nitro Classic and Nitro; Basic does not include it.
    private var hasNitro: Bool { [1, 2].contains(model.currentUser?.premiumType ?? 0) }

    var body: some View {
        Section {
            Button { isEditing = true } label: {
                TypingStyleRow(title: "Typing Indicator", value: hasNitro ? "" : "Requires Nitro")
            }
            .buttonStyle(.plain)
            .disabled(!hasNitro)
            // On the row, not the Section: a Section repeats modifiers on its header and footer, and they dismiss each other.
            .sheet(isPresented: $isEditing) {
                TypingStyleEditor(model: model)
            }
        } header: {
            Text("Experimental: Typing Indicator (Nitro only)", bundle: #bundle)
        } footer: {
            Text("Discord currently offers this only to Nitro members, as a beta. Others see it when you're the only one typing.")
        }
    }
}

private struct TypingStyleRow: View {
    let title: String
    let value: String

    var body: some View {
        LabeledContent(title) {
            HStack {
                Text(value).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
        }
        .contentShape(.rect)
    }
}

/// Follows the layout of Discord's mobile editor: preview, three emoji slots, animation,
/// phrase, "Surprise Me", "Remove", and an "Apply" button once something changed.
private struct TypingStyleEditor: View {
    private enum Sheet: Hashable, Identifiable {
        case emoji(Int), animation, phrase
        var id: Self { self }
    }

    private static let surprisePool = [
        "😀", "😂", "🥹", "😍", "😎", "🤓", "🥳", "😴", "🤯", "👻", "💀", "👽", "🤖", "🐱", "🐶", "🦊",
        "🐸", "🐙", "🦋", "🌸", "🌵", "🍄", "🌈", "⭐", "🔥", "✨", "🍕", "🍓", "🧋", "🎮", "🎧", "💖",
    ]
    private static let emptySlots = [TypingStyle.Emoji?](repeating: nil, count: 3)

    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var saved: TypingStyle?
    @State private var slots = Self.emptySlots
    @State private var animation = TypingStyle.Animation.still
    @State private var suggestion = 0
    @State private var sheet: Sheet?
    @State private var isLoaded = false
    @State private var isBusy = false
    @State private var message: String?

    private var draft: TypingStyle {
        let picked = slots.compactMap(\.self)
        return TypingStyle(
            emojis: picked, animation: picked.count == 3 ? animation.rawValue : 0, suggestion: suggestion
        )
    }

    private var hasChanges: Bool { draft != saved ?? TypingStyle(emojis: [], animation: 0, suggestion: 0) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Typing Indicator").font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
            Form {
                Section {
                    preview.frame(maxWidth: .infinity, minHeight: 110)
                }
                Section("Emojis") {
                    HStack(spacing: 8) {
                        ForEach(slots.indices, id: \.self) { slot($0) }
                    }
                    Button { sheet = .animation } label: {
                        TypingStyleRow(title: "Animation", value: draft.animation.label)
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.emojis.isEmpty)
                }
                Section {
                    Button { sheet = .phrase } label: {
                        TypingStyleRow(title: "Typing suggestion", value: "is \(draft.phrase)…")
                    }
                    .buttonStyle(.plain)
                } footer: {
                    Text("Pick all three emojis to use them. Only Nitro members can change this.")
                }
                Section {
                    Button("Surprise Me", systemImage: "dice", action: surprise)
                    Button("Remove", systemImage: "nosign", role: .destructive) {
                        slots = Self.emptySlots
                        animation = .still
                        suggestion = 0
                    }
                }
                if let message {
                    Text(message).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(!isLoaded || isBusy)
            if hasChanges, isLoaded {
                Button {
                    let style = draft
                    Task {
                        await run { try await $0.updateTypingStyle(style.emojis.isEmpty && style.suggestion == 0 ? nil : style) }
                        if message == nil { dismiss() }
                    }
                } label: {
                    Text("Apply").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(SakuraCordAccentColor.color)
                .disabled(isBusy)
                .padding()
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 560)
        #endif
        .sheet(item: $sheet, content: sheetContent)
        .task { await run { try await $0.typingStyle() } }
    }

    private var preview: some View {
        HStack(spacing: 8) {
            if draft.emojis.isEmpty {
                Image(systemName: "ellipsis").foregroundStyle(.secondary)
            } else {
                TypingStyleEmojis(style: draft, size: 28)
            }
            Text("**\(model.currentUser?.displayName ?? "You")** is \(draft.phrase)…")
        }
        .accessibilityElement(children: .combine)
    }

    private func slot(_ index: Int) -> some View {
        Button { sheet = .emoji(index) } label: {
            Group {
                if let emoji = slots[index] {
                    TypingStyleEmojiGlyph(emoji: emoji)
                } else {
                    Image(systemName: "face.smiling").font(.title2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(.quaternary, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Emoji \(index + 1) of 3\(slots[index].map { ", \($0.name)" } ?? "")")
    }

    @ViewBuilder private func sheetContent(_ kind: Sheet) -> some View {
        switch kind {
        case let .emoji(index):
            EmojiPickerView(model: model, useCase: .customStatus, dismiss: { sheet = nil }, select: { activation in
                switch activation.selection {
                case let .native(value): slots[index] = .init(id: nil, name: value)
                case let .custom(emoji): slots[index] = .init(id: emoji.id, name: emoji.name)
                }
                sheet = nil
            })
            .presentationDetents([.medium, .large])
        case .animation:
            VStack(spacing: 16) {
                TypingStyleEmojis(style: draft, size: 54).frame(minHeight: 80)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach([TypingStyle.Animation.still, .pulse, .ring, .wave], id: \.self) { option in
                        Button {
                            animation = option
                        } label: {
                            Text(option.label)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(.quaternary, in: .rect(cornerRadius: 12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(SakuraCordAccentColor.color, lineWidth: animation == option ? 2 : 0)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(animation == option ? .isSelected : [])
                    }
                }
                Button("Done") { sheet = nil }
            }
            .padding()
            .frame(minWidth: 320)
            .presentationDetents([.medium])
        case .phrase:
            Form {
                // Later presets are still a Discord experiment, so only an account already using one keeps it.
                Picker("Typing suggestion", selection: $suggestion) {
                    ForEach(TypingStyle.phrases.indices.filter { $0 < 8 || $0 == saved?.suggestion }, id: \.self) {
                        Text("is \(TypingStyle.phrases[$0])…").tag($0)
                    }
                }
                .pickerStyle(.inline)
                Button("Done") { sheet = nil }
            }
            .formStyle(.grouped)
            #if os(macOS)
                .frame(width: 320, height: 420)
            #endif
                .presentationDetents([.medium, .large])
        }
    }

    private func surprise() {
        slots = Self.surprisePool.shuffled().prefix(3).map { .init(id: nil, name: $0) }
        animation = [.pulse, .ring, .wave].randomElement() ?? .pulse
        suggestion = Int.random(in: 0 ..< 8)
    }

    private func run(_ request: (any ChatProvider) async throws -> TypingStyle?) async {
        let session = model.accountSession()
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let style = try await request(session.provider)
            guard !Task.isCancelled, model.isCurrentAccountSession(session) else { return }
            saved = style
            slots = style.flatMap { $0.emojis.isEmpty ? nil : $0.emojis } ?? Self.emptySlots
            animation = style?.animation ?? .still
            suggestion = style?.suggestion ?? 0
            isLoaded = true
        } catch {
            guard !Task.isCancelled, model.isCurrentAccountSession(session) else { return }
            message = error.localizedDescription
        }
    }
}

private struct TypingStyleEmojiGlyph: View {
    let emoji: TypingStyle.Emoji
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: 32, height: 32)
        .task(id: emoji) { image = await TypingStyleArtwork.images(for: [emoji]).first }
    }
}

private extension TypingStyle.Animation {
    var label: String {
        switch self {
        case .still: "None"
        case .pulse: "Pulse"
        case .ring: "Ring"
        case .wave: "Wave"
        }
    }
}
