import SwiftUI

/// Shown once before anything else so nobody signs in without seeing that this
/// is an unofficial client. Full text lives in docs/PRIVACY.md and docs/TERMS.md.
struct LegalNoticeView: View {
    let onAccept: () -> Void

    private static let docsURL = "https://github.com/Therewasnta12/SakuraCord-iOS/blob/HEAD/docs/"

    var body: some View {
        VStack(spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Before you start")
                        .font(.largeTitle.bold())
                    point("Unofficial", "SakuraCord is an independent app. It is not affiliated with or endorsed by Discord.")
                    point("A hobby project", "SakuraCord is a hobby project made for fun. It is not intended to harm Discord’s business, reputation, or standing in any way.")
                    point("May break Discord’s rules", "Using a third-party client may violate Discord’s Terms of Service, and Discord may restrict or ban accounts that use one.")
                    point("Your risk", "You use SakuraCord at your own risk. It comes with no warranty.")
                    point("Your data", "We collect nothing. Your login token stays in this device’s Keychain and is only sent to Discord.")
                    Link("Terms of use", destination: URL(string: Self.docsURL + "TERMS.md")!)
                        .padding(.top, 4)
                    if let policy = AboutResources.privacyPolicy {
                        AboutMarkdownTextView(document: policy)
                    } else {
                        Link("Privacy policy", destination: URL(string: Self.docsURL + "PRIVACY.md")!)
                    }
                }
                .frame(maxWidth: 480, alignment: .leading)
                .padding(.horizontal, 24)
            }
            Button("I understand and agree", action: onAccept)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .accessibilityAddTraits(.isModal)
    }

    private func point(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary)
        }
    }
}
