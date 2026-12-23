import SwiftUI

/// Shown before anything else so nobody signs in without seeing that this is an
/// unofficial client. Laid out like Apple's setup screens: Terms and Conditions
/// (Disagree / Agree with a confirmation), then Data & Privacy (Continue).
/// Full text lives in docs/PRIVACY.md and docs/TERMS.md.
struct LegalNoticeView: View {
    /// Nil when reopened from Settings, where there is nothing left to accept.
    var onAccept: (() -> Void)?

    @State private var showsPrivacy = false
    @State private var confirmsAgreement = false
    @State private var declined = false
    @State private var showsFullPolicy = false

    var body: some View {
        Group {
            if let onAccept {
                if showsPrivacy {
                    privacyStep(onAccept).transition(.push(from: .trailing))
                } else {
                    termsStep.transition(.push(from: .leading))
                }
            } else {
                reader
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SakuraCordThemeBackground().ignoresSafeArea() }
        .accessibilityAddTraits(onAccept == nil ? [] : .isModal)
    }

    private var termsStep: some View {
        VStack(spacing: 0) {
            Text("Terms and Conditions")
                .font(.title2.bold())
                .padding(.vertical, 16)
            ScrollView { termsContent }
        }
        .safeAreaInset(edge: .bottom) {
            GlassEffectContainer {
                HStack {
                    Button("Disagree") { declined = true }
                        .buttonStyle(.glass)
                    Spacer()
                    Button("Agree") { confirmsAgreement = true }
                        .buttonStyle(.glassProminent)
                }
                .controlSize(.large)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .alert("Terms and Conditions", isPresented: $confirmsAgreement) {
            Button("Cancel", role: .cancel) {}
            Button("Agree") { withAnimation(.smooth) { showsPrivacy = true } }
        } message: {
            Text("I have read and agree to the Terms and Conditions.")
        }
        .alert("Agreement required", isPresented: $declined) {
            Button("OK") {}
        } message: {
            Text("You need to agree to the terms to use SakuraCord for iOS.")
        }
    }

    private func privacyStep(_ onAccept: @escaping () -> Void) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Data & Privacy")
                .font(.largeTitle.bold())
            Text("SakuraCord for iOS has no analytics. Your login token stays in this device’s Keychain and is only sent to Discord. Bug reports are sent only when you choose to.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
            Button("See how your data is managed…") { showsFullPolicy = true }
            Spacer()
            Button(action: onAccept) {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .frame(maxWidth: 360)
        }
        .padding(24)
        .sheet(isPresented: $showsFullPolicy) {
            NavigationStack {
                ScrollView {
                    AboutMarkdownTextView(document: LegalText.privacyPolicy)
                        .padding(24)
                }
                .navigationTitle("Privacy Policy")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showsFullPolicy = false }
                    }
                }
            }
        }
    }

    /// Settings > About: everything on one page, nothing to accept.
    private var reader: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                termsContent
                AboutMarkdownTextView(document: LegalText.privacyPolicy)
            }
            .frame(maxWidth: 480, alignment: .leading)
            .padding(.horizontal, 24)
        }
    }

    private var termsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            point("Unofficial", "SakuraCord for iOS is an unofficial project ported from SakuraCord for macOS, the original project, to iOS. The iPadOS port is a separate project by someone else. None of them is affiliated with or endorsed by Discord.")
            point("A hobby project", "SakuraCord for iOS is a hobby project made for fun. It is not intended to harm Discord’s business, reputation, or standing in any way.")
            point("May break Discord’s rules", "Using a third-party client may violate Discord’s Terms of Service, and Discord may restrict or ban accounts that use one.")
            point("Your risk", "You use SakuraCord for iOS at your own risk. It comes with no warranty.")
            point("Your data", "No analytics. Your login token stays in this device’s Keychain and is only sent to Discord. A bug report, with diagnostics if you include them, is sent only when you press Send, and is posted publicly on GitHub.")
            AboutMarkdownTextView(document: LegalText.terms)
        }
        .frame(maxWidth: 480, alignment: .leading)
        .padding(.horizontal, 24)
    }

    private func point(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary)
        }
    }
}
