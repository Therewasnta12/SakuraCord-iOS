import AppKitShim
import DiscordProtocol
import SwiftUI

struct AboutSettingsPage: View {
    @ObservedObject var updateController: AppUpdateController
    let state: SettingsViewState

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
            RustNetworkingSection()
            acknowledgements
        }
    }

    private var versionInformation: AboutVersionInformation {
        AboutVersionInformation()
    }

    private var aboutHeader: some View {
        VStack(spacing: InterfaceScale.metric(6)) {
            Image(uiImage: UIImage(named: "SakuraCordAboutLogo", in: .module, compatibleWith: nil)!)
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

    @ViewBuilder
    private var projectLinks: some View {
        let sources: [AboutProjectLink] = [.source, .iPadPort, .iOSPort]
        projectLinkSection("External Links", AboutProjectLink.allCases.filter { !sources.contains($0) })
        projectLinkSection("Source", sources)
    }

    private func projectLinkSection(_ header: LocalizedStringKey, _ links: [AboutProjectLink]) -> some View {
        Section {
            ForEach(links) { link in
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
            Text(header, bundle: #bundle)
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
        case .source, .iPadPort, .iOSPort:
            SakuraCordSystemSymbol.bundledImage("github")
        case .support:
            SakuraCordSystemSymbol.bundledImage("discord")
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

/// The one Rust networking switch, shown under About and on the Experimental page.
struct RustNetworkingSection: View {
    @State private var pending: Bool?

    var body: some View {
        Section {
            Toggle(
                "Rust Networking (Beta)",
                isOn: Binding(get: { RustNetworking.isEnabled }, set: { pending = $0 })
            )
        } header: {
            Text("Networking", bundle: #bundle)
        } footer: {
            Text("Connects to Discord through SakuraCord’s Rust network stack instead of the standard one.")
        }
        .alert(
            pending == true ? "Turn On Rust Networking?" : "Turn Off Rust Networking?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { enable in
            Button(enable ? "Turn On and Restart" : "Turn Off and Restart") {
                UserDefaults.standard.set(enable, forKey: RustNetworking.defaultsKey)
                // iOS can't relaunch an app; it closes and the next launch uses the chosen stack.
                exit(0)
            }
            Button("Cancel", role: .cancel) {}
        } message: { enable in
            Text(enable
                ? "Rust networking is in beta and may be unstable. SakuraCord restarts to switch network stacks."
                : "SakuraCord restarts to switch back to the standard network stack.")
        }
    }
}

struct StackedTypingAvatarsSection: View {
    @AppStorage("dev.sakuracord.typing.stacked-avatars") private var stacksTypingAvatars = false

    var body: some View {
        Section {
            Toggle("Stacked Typing Avatars", isOn: $stacksTypingAvatars)
        } header: {
            Text("Typing Indicator")
        } footer: {
            Text("In servers and group chats, shows everyone who is typing as a stack of profile pictures inside the typing bubble, instead of only the newest typist beside it.")
        }
    }
}

struct GlassSendingPillSection: View {
    @AppStorage(MessageOutboxPresentation.glassSendingPillDefaultsKey) private var isOn = false

    var body: some View {
        Section {
            Toggle("Glass Sending Pill", isOn: Binding(
                get: { isOn },
                set: {
                    isOn = $0
                    MessageOutboxPresentation.usesGlassSendingPill = $0
                }
            ))
        } header: {
            Text("Messages")
        } footer: {
            Text("Shows an iMessage-style Liquid Glass pill on messages with attachments while they send, instead of dimming them.")
        }
    }
}

/// The phone's Experimental page: features still in beta.
struct ExperimentalSettingsView: View {
    let state: SettingsViewState

    var body: some View {
        SettingsPageForm(page: .experimental, state: state) {
            RustNetworkingSection()
            FocusSyncSection()
            StackedTypingAvatarsSection()
            GlassSendingPillSection()
        }
    }
}
