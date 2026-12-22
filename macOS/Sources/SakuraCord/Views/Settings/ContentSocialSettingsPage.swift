import SwiftUI

struct ContentSocialSettingsPage: View {
    let model: AppModel
    let state: SettingsViewState

    @State private var filters = SensitiveContentFilters()
    @State private var showsFilters = false

    var body: some View {
        NavigationStack {
            SettingsPageForm(page: .contentSocial, state: state) {
                Section {
                    Button {
                        showsFilters = true
                    } label: {
                        LabeledContent {
                            Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                        } label: {
                            Text("Sensitive content filters", bundle: #bundle)
                        }
                    }
                    .buttonStyle(.plain)
                    .settingsControlAnchor(.sensitiveContentFilters, state: state)
                }
                AccountPrivacySettingsSections(model: model, state: state)
            }
            .navigationDestination(isPresented: $showsFilters) {
                SensitiveContentSettingsPage(filters: $filters, isRestricted: model.restrictsSensitiveContent)
            }
        }
        .task {
            filters = model.privacySafetySettings.sensitiveContent
        }
        .onChange(of: filters) { _, newValue in
            var settings = model.privacySafetySettings
            settings.sensitiveContent = newValue
            model.applyPrivacySafetySettings(settings)
        }
        .onChange(of: state.revealRequest?.id) {
            guard state.revealRequest?.destination.page == .contentSocial else { return }
            showsFilters = false
        }
    }
}
