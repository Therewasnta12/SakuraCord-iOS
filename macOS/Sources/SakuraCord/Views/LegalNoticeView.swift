import SwiftUI

/// Shown once before anything else so nobody signs in without seeing that this
/// is an unofficial client. Full text lives in docs/PRIVACY.md and docs/TERMS.md.
struct LegalNoticeView: View {
    /// Nil when reopened from Settings, where there is nothing left to accept.
    var onAccept: (() -> Void)?
    /// The notice and terms come first; the privacy policy is its own step before accepting.
    @State private var showsPolicy = false

    private var showsTerms: Bool { !showsPolicy || onAccept == nil }
    private var showsPrivacyPolicy: Bool { showsPolicy || onAccept == nil }

    var body: some View {
        VStack(spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if showsTerms {
                        Text("Before you start")
                            .font(.largeTitle.bold())
                        point("Unofficial", "SakuraCord for iOS is an unofficial project ported from SakuraCord for macOS, the original project, to iOS. The iPadOS port is a separate project by someone else. None of them is affiliated with or endorsed by Discord.")
                        point("A hobby project", "SakuraCord for iOS is a hobby project made for fun. It is not intended to harm Discord’s business, reputation, or standing in any way.")
                        point("May break Discord’s rules", "Using a third-party client may violate Discord’s Terms of Service, and Discord may restrict or ban accounts that use one.")
                        point("Your risk", "You use SakuraCord for iOS at your own risk. It comes with no warranty.")
                        point("Your data", "We collect nothing. Your login token stays in this device’s Keychain and is only sent to Discord.")
                        AboutMarkdownTextView(document: LegalText.terms)
                    }
                    if showsPrivacyPolicy {
                        if onAccept != nil {
                            Text("Privacy Policy")
                                .font(.largeTitle.bold())
                        }
                        AboutMarkdownTextView(document: LegalText.privacyPolicy)
                    }
                }
                .frame(maxWidth: 480, alignment: .leading)
                .padding(.horizontal, 24)
            }
            .id(showsPolicy)
            .transition(.push(from: .trailing))
            if let onAccept {
                Button(showsPolicy ? "I understand and agree" : "Continue") {
                    if showsPolicy {
                        onAccept()
                    } else {
                        withAnimation(.smooth) { showsPolicy = true }
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .accessibilityAddTraits(onAccept == nil ? [] : .isModal)
    }

    private func point(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary)
        }
    }
}
