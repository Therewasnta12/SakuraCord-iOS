import SwiftUI

struct SensitiveContentSettingsPage: View {
    @Binding var filters: SensitiveContentFilters
    let isRestricted: Bool

    var body: some View {
        Form {
            if isRestricted {
                Section {
                    Label("You're in the teen age group, so some settings can't be changed.", systemImage: "info.circle")
                }
            }
            section(
                "Mature Sexual Media", category: $filters.mature,
                footer: "Media Discord flags as sexually explicit."
            )
            section(
                "Graphic Media", category: $filters.graphic,
                footer: "Media Discord flags as violent, gory or showing self-harm."
            )
        }
        .formStyle(.grouped)
        .navigationTitle("Sensitive content filters")
    }

    private func section(
        _ title: LocalizedStringKey,
        category: Binding<SensitiveContentFilters.Category>,
        footer: LocalizedStringKey
    ) -> some View {
        Section {
            picker("Direct messages from friends", selection: category.friends)
            picker("Direct messages from others", selection: category.others)
            picker(
                "Messages in server channels",
                selection: isRestricted ? .constant(.blur) : category.servers
            )
            .disabled(isRestricted)
        } header: {
            Text(title, bundle: #bundle)
        } footer: {
            Text(footer, bundle: #bundle)
        }
    }

    private func picker(_ title: LocalizedStringKey, selection: Binding<SensitiveContentMode>) -> some View {
        Picker(title, selection: selection) {
            if !isRestricted { Text("Off", bundle: #bundle).tag(SensitiveContentMode.off) }
            Text("Blur", bundle: #bundle).tag(SensitiveContentMode.blur)
            Text("Hide", bundle: #bundle).tag(SensitiveContentMode.hide)
        }
    }
}
