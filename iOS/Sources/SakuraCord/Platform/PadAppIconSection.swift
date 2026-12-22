@testable import SakuraCordCore
import SwiftUI
import UIKit

/// Switches between the icons compiled into the app.
struct PadAppIconSection: View {
    private static let defaultName = "SakuraCord Nightly"
    // The asset compiler lists every alternate icon here, so adding one needs no code.
    private static let alternates: [String] = {
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        return (icons?["CFBundleAlternateIcons"] as? [String: Any])?.keys.sorted() ?? []
    }()

    @State private var selected = UIApplication.shared.alternateIconName
    @State private var failure: String?

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons, !Self.alternates.isEmpty {
            Section {
                row(nil)
                ForEach(Self.alternates, id: \.self) { row($0) }
            } header: {
                Text("App Icon")
            } footer: {
                if let failure { Text(failure) }
            }
        }
    }

    private func row(_ name: String?) -> some View {
        Button {
            Task {
                do {
                    try await UIApplication.shared.setAlternateIconName(name)
                    selected = name
                    failure = nil
                } catch {
                    failure = error.localizedDescription
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image("\(name ?? Self.defaultName) Preview", bundle: .main)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(verbatim: name ?? "Default")
                Spacer()
                if selected == name { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == name ? .isSelected : [])
    }
}
