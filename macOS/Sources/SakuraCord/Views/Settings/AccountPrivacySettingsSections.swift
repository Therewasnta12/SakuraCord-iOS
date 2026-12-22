import DiscordProtocol
import SakuraCordModels
import SwiftUI

/// The privacy settings saved to the Discord account, written only on a tap.
struct AccountPrivacySettingsSections: View {
    let model: AppModel
    let state: SettingsViewState

    @State private var value: AccountPrivacySettings?
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var provider: (any AccountPrivacySettingsProviding)? {
        model.provider as? any AccountPrivacySettingsProviding
    }

    var body: some View {
        Section {
            Picker(selection: binding(\.spamFilter) { try await $0.updateDirectMessageSpamFilter($1) }) {
                option("Filter all", "All DMs will be filtered for spam", .all)
                option("Filter from non-friends", "DMs from non-friends will be filtered for spam", .nonFriends)
                option("Do not filter", "DMs will not be filtered for spam", .off)
            } label: {
                Text("Direct Message spam", bundle: #bundle)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .disabled(value == nil || isSaving)
            .settingsControlAnchor(.directMessageSpamFilter, state: state)
        } header: {
            Text("Direct Message spam", bundle: #bundle)
        } footer: {
            Text("Automatically send DMs that may contain spam into a separate spam inbox.", bundle: #bundle)
        }
        .task { value = await provider?.accountPrivacySettings() }

        Section {
            Toggle(isOn: binding(\.sharesActivity) { try await $0.updateSharesActivity($1) }) {
                Text("Share my activity", bundle: #bundle)
                Text(
                    "Share activity information from games and connected apps I use, including when and how I engage.",
                    bundle: #bundle
                )
            }
            .tint(SakuraCordAccentColor.color)
            .disabled(value == nil || isSaving)
            .settingsControlAnchor(.shareActivity, state: state)
        } header: {
            Text("Activity Sharing", bundle: #bundle)
        } footer: {
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
        }
    }

    private func option(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ filter: DirectMessageSpamFilter
    ) -> some View {
        VStack(alignment: .leading) {
            Text(title, bundle: #bundle)
            Text(detail, bundle: #bundle).font(.caption).foregroundStyle(.secondary)
        }
        .tag(filter)
    }

    private func binding<Field: Sendable>(
        _ keyPath: WritableKeyPath<AccountPrivacySettings, Field> & Sendable,
        save: @escaping @Sendable (any AccountPrivacySettingsProviding, Field) async throws -> Void
    ) -> Binding<Field> {
        Binding {
            (value ?? AccountPrivacySettings())[keyPath: keyPath]
        } set: { newValue in
            guard let provider else { return }
            value?[keyPath: keyPath] = newValue
            isSaving = true
            errorMessage = nil
            Task {
                do {
                    try await save(provider, newValue)
                } catch {
                    errorMessage = error.localizedDescription
                }
                // What Discord holds, whether or not the save went through.
                value = await provider.accountPrivacySettings()
                isSaving = false
            }
        }
    }
}
