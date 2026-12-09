import DiscordProtocol
import SwiftUI

struct AboutSettingsPage: View {
    @ObservedObject var updateController: AppUpdateController
    let state: SettingsViewState
    @State private var pendingRustNetworking: Bool?

    @Environment(\.openURL) private var openURL
    @State private var navigationPath: [AboutDestination] = []

    var body: some View {
        NavigationStack(path: $navigationPath) {
            aboutOverview
                .navigationDestination(for: AboutDestination.self) { destination in
                    switch destination {
                    case .changelog:
                        AboutChangelogPage(
                            releaseNotes: AboutResources.packagedReleaseNotes
                        )
                    case .acknowledgements:
                        AboutAcknowledgementsPage(
                            acknowledgements: AboutResources.packagedAcknowledgements
                        )
                    }
                }
        }
        .onChange(of: state.revealRequest?.id) {
            guard state.revealRequest?.destination.page == .about else { return }
            navigationPath.removeAll()
        }
    }

    private var aboutOverview: some View {
        SettingsPageForm(page: .about, state: state) {
            aboutHeader
                .padding(.horizontal, InterfaceScale.metric(32))
                .padding(.vertical, InterfaceScale.metric(8))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            SoftwareUpdateOverviewSection(
                updateController: updateController,
                state: state,
                checkForUpdatesControlID: .aboutCheckForUpdates,
                changelogControlID: .aboutChangelog,
                changelogDestination: AboutDestination.changelog
            )
            projectLinks
            rustNetworking
            acknowledgements
        }
        .alert(
            pendingRustNetworking == true ? "Turn On Rust Networking?" : "Turn Off Rust Networking?",
            isPresented: Binding(get: { pendingRustNetworking != nil }, set: { if !$0 { pendingRustNetworking = nil } }),
            presenting: pendingRustNetworking
        ) { enable in
            Button(enable ? "Turn On and Restart" : "Turn Off and Restart") {
                UserDefaults.standard.set(enable, forKey: RustNetworking.defaultsKey)
                restartApp()
            }
            Button("Cancel", role: .cancel) {}
        } message: { enable in
            Text(enable
                ? "Rust networking is in beta and may be unstable. SakuraCord restarts to switch network stacks."
                : "SakuraCord restarts to switch back to the standard network stack.")
        }
    }

    private var rustNetworking: some View {
        Section {
            Toggle(
                "Rust Networking (Beta)",
                isOn: Binding(get: { RustNetworking.isEnabled }, set: { pendingRustNetworking = $0 })
            )
        } header: {
            Text("Networking", bundle: #bundle)
        } footer: {
            Text("Connects to Discord through SakuraCord’s Rust network stack instead of the standard one.")
        }
    }

    private func restartApp() {
        #if os(macOS)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
        #else
        // iOS can't relaunch an app; it closes and the next launch uses the new stack.
        exit(0)
        #endif
    }

    private var versionInformation: AboutVersionInformation {
        AboutVersionInformation()
    }

    private var aboutHeader: some View {
        VStack(spacing: InterfaceScale.metric(6)) {
            Image("SakuraCordAboutLogo", bundle: .module)
                .resizable()
                .scaledToFit()
                .frame(width: InterfaceScale.metric(80), height: InterfaceScale.metric(80))
                .accessibilityLabel("SakuraCord logo")

            Text("SakuraCord")
                .font(.interface(.title).bold())
                .foregroundStyle(.primary.opacity(0.86))

            Text(versionInformation.prefixedDisplay)
                .font(.interface(.subheadline).weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .settingsControlAnchor(.aboutVersionInformation, state: state)
    }

    private var projectLinks: some View {
        Section {
            ForEach(AboutProjectLink.allCases) { link in
                Button {
                    openURL(link.url)
                } label: {
                    externalLinkLabel(link)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .settingsControlAnchor(link.controlID, state: state)
            }
        } header: {
            Text("External Links", bundle: #bundle)
        }
    }

    private func externalLinkLabel(_ link: AboutProjectLink) -> some View {
        HStack {
            Label {
                Text(link.title)
            } icon: {
                externalLinkIcon(link)
            }

            Spacer()

            Image(systemName: "arrow.up.right")
                .font(.interface(.caption).weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
    }

    @ViewBuilder
    private func externalLinkIcon(_ link: AboutProjectLink) -> some View {
        switch link {
        case .website:
            Image(systemName: "globe")
        case .roadmap:
            Image(systemName: "map")
        case .source:
            Image("github", bundle: .module)
        case .support:
            Image("discord", bundle: .module)
        case .sponsor:
            Image(systemName: "heart")
        }
    }

    private var acknowledgements: some View {
        Section {
            NavigationLink(value: AboutDestination.acknowledgements) {
                Label("Third-Party Acknowledgements", systemImage: "doc.text")
            }
            .settingsControlAnchor(.aboutAcknowledgements, state: state)
        } footer: {
            disclaimer
        }
    }

    private var disclaimer: some View {
        Text(
            "SakuraCord is an independent project, is not affiliated with Discord, "
                + "and connects through an unsupported third-party client."
        )
        .font(.interface(.caption))
        .foregroundStyle(.tertiary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .settingsControlAnchor(.aboutDisclaimer, state: state)
    }

}

private enum AboutDestination: Hashable {
    case changelog
    case acknowledgements
}
