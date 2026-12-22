import DiscordProtocol
import SakuraCordModels
import SwiftUI

/// Edits the account's own typing indicator, which Discord limits to Nitro.
struct TypingStyleSettingsSection: View {
    let model: AppModel

    /// The account's saved style; its emojis stay unless new ones are typed.
    @State private var saved: TypingStyle?
    @State private var newEmojis = ""
    @State private var animation = TypingStyle.Animation.still
    @State private var suggestion = 0
    @State private var isLoaded = false
    @State private var isBusy = false
    @State private var message: String?

    /// Nitro Classic and Nitro; Basic does not include it.
    private var hasNitro: Bool { [1, 2].contains(model.currentUser?.premiumType ?? 0) }

    private var typed: [TypingStyle.Emoji] {
        newEmojis.filter { !$0.isWhitespace }.map { .init(id: nil, name: String($0)) }
    }

    private var emojis: [TypingStyle.Emoji] { newEmojis.isEmpty ? saved?.emojis ?? [] : typed }

    private var isValid: Bool {
        newEmojis.isEmpty
            || (typed.count == 3 && typed.allSatisfy { emoji in
                emoji.name.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
            })
    }

    var body: some View {
        Section {
            if !hasNitro {
                Text("Requires Discord Nitro. Your account can't change its typing indicator.")
                    .foregroundStyle(.secondary)
            } else {
                if let saved, !saved.emojis.isEmpty {
                    LabeledContent("Current emojis") { TypingStyleEmojis(style: saved) }
                }
                TextField("Three new emojis", text: $newEmojis)
                Picker("Phrase", selection: $suggestion) {
                    // Later presets are still a Discord experiment, so only an account already using one keeps it.
                    ForEach(TypingStyle.phrases.indices.filter { $0 < 8 || $0 == saved?.suggestion }, id: \.self) {
                        Text("is \(TypingStyle.phrases[$0])…").tag($0)
                    }
                }
                Picker("Animation", selection: $animation) {
                    Text("None").tag(TypingStyle.Animation.still)
                    Text("Pulse").tag(TypingStyle.Animation.pulse)
                    Text("Ring").tag(TypingStyle.Animation.ring)
                    Text("Wave").tag(TypingStyle.Animation.wave)
                }
                .disabled(emojis.isEmpty)
                Button("Save to Discord") {
                    let style = TypingStyle(emojis: emojis, animation: animation.rawValue, suggestion: suggestion)
                    save(style.emojis.isEmpty && suggestion == 0 ? nil : style)
                }
                .disabled(!isLoaded || isBusy || !isValid)
                Button("Reset to Discord's default", role: .destructive) { save(nil) }
                    .disabled(!isLoaded || isBusy || saved == nil)
                if let message {
                    Text(message).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Experimental: Typing Indicator (Nitro only)", bundle: #bundle)
        } footer: {
            Text("Discord currently offers this only to Nitro members, as a beta. Others see it when you're the only one typing.")
        }
        .task(id: hasNitro) {
            guard hasNitro else { return }
            await run { try await $0.typingStyle() }
        }
    }

    private func save(_ style: TypingStyle?) {
        Task { await run { try await $0.updateTypingStyle(style) } }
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
            newEmojis = ""
            animation = style?.animation ?? .still
            suggestion = style?.suggestion ?? 0
            isLoaded = true
        } catch {
            guard !Task.isCancelled, model.isCurrentAccountSession(session) else { return }
            message = error.localizedDescription
        }
    }
}
