import AppKitShim
import DiscordProtocol
import SwiftUI

struct AboutSettingsPage: View {
    @ObservedObject var updateController: AppUpdateController
    let state: SettingsViewState

    @Environment(\.openURL) private var openURL
    @State private var navigationPath: [AboutDestination] = []
    @State private var logoTaps = 0
    @State private var showsPebble = false

    var body: some View {
        NavigationStack(path: $navigationPath) {
            aboutOverview
                .sheet(isPresented: $showsPebble) {
                    PebbleAtMacBook()
                        .presentationDetents([.height(260)])
                        .presentationBackground(.thinMaterial)
                }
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
                    case .privacyPolicy:
                        AboutDocumentDetailPage(document: LegalText.privacyPolicy)
                            .navigationTitle("Privacy Policy")
                            .containerBackground(for: .navigation) { SakuraCordThemeBackground() }
                    case .legal:
                        LegalNoticeView()
                            .navigationTitle("Terms & Agreement")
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
                .onTapGesture {
                    logoTaps += 1
                    if logoTaps == 10 { (logoTaps, showsPebble) = (0, true) }
                }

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
            NavigationLink(value: AboutDestination.privacyPolicy) {
                Label("Privacy Policy", systemImage: "hand.raised")
            }
            NavigationLink(value: AboutDestination.legal) {
                Label("Terms & Agreement", systemImage: "checkmark.seal")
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
    case privacyPolicy
    case legal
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

struct SpatialAudioSection: View {
    @AppStorage("dev.sakuracord.audio.spatial-airpods") private var spatializesOnAirPods = false

    var body: some View {
        Section {
            Toggle("Spatial Audio on AirPods", isOn: $spatializesOnAirPods)
        } header: {
            Text("Audio")
        } footer: {
            Text("Spatializes voice messages and app sounds while AirPods are connected. Other headphones and speakers keep plain stereo. Videos already follow the system’s Spatial Audio setting. Applies from the next sound.")
        }
    }
}

struct MetalTimelineSection: View {
    let state: SettingsViewState
    @AppStorage(MetalFeature.masterKey) private var enabled = false
    @AppStorage(MetalFeature.animatedMedia.key) private var animatedMedia = true
    @AppStorage(MetalFeature.profileEffects.key) private var profileEffects = true
    @AppStorage(MetalFeature.profileDecorations.key) private var profileDecorations = true

    var body: some View {
        Section {
            Toggle("Metal hardware acceleration", isOn: $enabled)
                .settingsControlAnchor(.timelineGPUDrawing, state: state)
            Group {
                Toggle("Animated media", isOn: $animatedMedia)
                Toggle("Profile effects", isOn: $profileEffects)
                Toggle("Profile decorations", isOn: $profileDecorations)
            }
            .disabled(!enabled)
        } header: {
            Text("Rendering")
        } footer: {
            Text("Draws on the GPU through Metal instead of the main thread. The master switch covers the message timeline and its scrolling; animated media, profile effects and profile decorations render their frames through Metal and can each be turned off if one misbehaves. Metal copies each frame into GPU memory, so animations use more memory. Reopen a chat or profile to apply.")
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
            SpatialAudioSection()
            MetalTimelineSection(state: state)
        }
    }
}

/// Found by tapping the About logo ten times: a pebble hard at work on its MacBook.
private struct PebbleAtMacBook: View {
    private static let art = [
        "........................................",
        "........................................",
        "......................kkkkkkkkkkkkkkkk..",
        "......................ksssssssssssssssk.",
        "......................ksbbbbbbbbbbbbbsk.",
        "......................ksbbbbbbbbbbbbbsk.",
        ".....kkkkkk...........ksbbaaabbbbbbbbsk.",
        "...kkggggggkk.........ksbbbbbbbbbbbbbsk.",
        "..kggwggggggggk.......ksbbaaaaabbbbbbsk.",
        ".kgwgggggggggggk......ksbbbbbbbbbbbbbsk.",
        ".kggggkgggkggggk......ksbbaaabbbbbbbbsk.",
        "kgggggkgggkgggggk.....ksbbbbbbbbbbbbbsk.",
        "kggpgggggggggpgggk....ksssssssssssssssk.",
        "kgggggggkgggggggggk...kkkkkkkkkkkkkkkkk.",
        "kdgggggggkkggggggggkkk..................",
        ".kddggggggggggggggggkkkk................",
        "..kkddddddddddddddddk..kkkkkkkkkkkkkkkkk",
        "....kkkkkkkkkkkkkkkkk..ksssssssssssssssk",
        ".......................kkkkkkkkkkkkkkkkk",
    ]

    private static let colors: [Character: Color] = [
        "k": Color(white: 0.12), "g": Color(white: 0.62), "w": Color(white: 0.85), "d": Color(white: 0.45),
        "p": .pink.opacity(0.7), "s": Color(white: 0.78), "b": Color(red: 0.35, green: 0.55, blue: 0.95), "a": .white,
    ]

    var body: some View {
        VStack(spacing: 16) {
            Canvas { context, size in
                let pixel = floor(min(size.width / 40, size.height / CGFloat(Self.art.count)))
                for (row, line) in Self.art.enumerated() {
                    for (column, key) in line.enumerated() {
                        guard let color = Self.colors[key] else { continue }
                        context.fill(Path(CGRect(x: CGFloat(column) * pixel, y: CGFloat(row) * pixel, width: pixel, height: pixel)), with: .color(color))
                    }
                }
            }
            .frame(width: 240, height: 114)
            .accessibilityLabel("A pixel-art pebble using a MacBook")
            Text("You found Pebble. It's busy shipping SakuraCord.")
                .font(.interface(.subheadline))
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
