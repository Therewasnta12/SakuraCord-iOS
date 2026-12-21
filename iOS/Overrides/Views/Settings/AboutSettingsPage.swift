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
                        .presentationDetents([.height(340)])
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

/// Found by tapping the About logo ten times: a pebble hard at work in VS Code on its MacBook.
private struct PebbleAtMacBook: View {
    private static let art = [
        "................................................",
        "................................................",
        "................................................",
        "........................mmmmmmmmmmmmmmmmmmmmmmm.",
        "........................mnnnnnnnnnnnnnnnnnnnnnm.",
        "........................mnvvvvvvvvvvvvvvvvvvvnm.",
        "........................mnvvvvvvvvvvvvvvvvvvvnm.",
        "........................mnvvvvvvvvvvvvvvvvvvvnm.",
        "........................mnvvvvvvvvvvvvvvvvvvvnm.",
        "........................mnvvvvvvvvvvvvvvvvvvvnm.",
        ".........12211..........mnvvvvvvvvvvvvvvvvvvvnm.",
        ".....1111162111232......mnvvvvvvvvvvvvvvvvvvvnm.",
        "...11111112111233344....mnvvvvvvvvvvvvvvvvvvvnm.",
        "..1211111111232232344...mnvvvvvvvvvvvvvvvvvvvnm.",
        "..1111222112222233345...mnvvvvvvvvvvvvvvvvvvvnm.",
        ".112126222232334363455..mnvvvvvvvvvvvvvvvvvvvnm.",
        ".311222233234343435465..mnnnnnnnnnnnnnnnnnnnnnm.",
        ".222222233336333445455..mmmmmmmmmmmmmmmmmmmmmmm.",
        "..3333333444334545555mmmmmmmmmmmmmmmmmmmmmmmmmmm",
        "..4333633434444555555nnnnnnnnnnnnnnnnnnnnnnnnnnn",
        "...34334444445556655..mmmmmmmmmmmmmmmmmmmmmmmmm.",
        ".....5544545555555....ooooooooooooooooooooooooo.",
        ".........55555..................................",
        "...ooooooooooooooooooo..........................",
    ]

    /// The pebble's shades, lit from the top left, then the laptop's aluminium and the shadow beneath both.
    private static let colors: [Character: Color] = [
        "1": Color(red: 0.74, green: 0.72, blue: 0.68), "2": Color(red: 0.62, green: 0.60, blue: 0.56),
        "3": Color(red: 0.52, green: 0.50, blue: 0.47), "4": Color(red: 0.42, green: 0.40, blue: 0.38),
        "5": Color(red: 0.32, green: 0.31, blue: 0.29), "6": Color(red: 0.26, green: 0.25, blue: 0.24),
        "m": Color(white: 0.55), "n": Color(white: 0.75), "o": .black.opacity(0.18),
    ]

    /// Line lengths and syntax colors of the code being typed, one keystroke per tick.
    private static let code: [(indent: Int, length: Int, color: Color)] = [
        (0, 9, .purple), (1, 12, .cyan), (2, 10, .orange), (2, 13, .cyan), (1, 3, .purple), (1, 11, .green), (0, 2, .purple),
    ]

    @Environment(\.dismiss) private var dismiss
    /// Where the player's sword is, once Pebble has been tapped.
    @State private var sword: CGPoint?
    @State private var swordTilt = Angle.zero
    @State private var pebbleArmed = false
    @State private var pebbleSwing = Angle.degrees(-30)
    @State private var jolt = 0
    @State private var hits = 0

    /// The canvas sits here in the arena; one art pixel is 6 points.
    private static let canvasOrigin = CGPoint(x: 16, y: 72)
    private static let pebble = CGRect(x: 16 + 6, y: 72 + 60, width: 132, height: 84)

    var body: some View {
        ZStack(alignment: .topLeading) {
            TimelineView(.periodic(from: .now, by: 0.12)) { timeline in
                let tick = Int(timeline.date.timeIntervalSinceReferenceDate / 0.12)
                Canvas { context, size in
                    let pixel = floor(min(size.width / 48, size.height / CGFloat(Self.art.count)))
                    func fill(_ x: Int, _ y: Int, _ width: Int = 1, _ color: Color) {
                        context.fill(Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: CGFloat(width) * pixel, height: pixel)), with: .color(color))
                    }
                    for (row, line) in Self.art.enumerated() {
                        for (column, key) in line.enumerated() {
                            // Only the stone and its shadow move when it's hit.
                            let shift = key.isNumber || key == "o" && column < 23 ? jolt : 0
                            if let color = Self.colors[key] { fill(column + shift, row, 1, color) }
                        }
                    }
                    drawEditor(fill, typed: tick % 110)
                }
            }
            .frame(width: 288, height: 144)
            .offset(x: Self.canvasOrigin.x, y: Self.canvasOrigin.y)
            .accessibilityLabel("A pixel-art pebble writing code in VS Code on a MacBook")

            Color.clear
                .frame(width: Self.pebble.width, height: Self.pebble.height)
                .contentShape(.rect)
                .offset(x: Self.pebble.minX, y: Self.pebble.minY)
                .onTapGesture { withAnimation(.spring(duration: 0.4, bounce: 0.5)) { sword = sword ?? CGPoint(x: 240, y: 50) } }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Pebble")

            if pebbleArmed {
                PixelSword(blade: Color(white: 0.6))
                    .rotationEffect(pebbleSwing, anchor: .bottom)
                    .position(x: Self.pebble.maxX - 14, y: Self.pebble.minY + 2)
                    .transition(.scale(scale: 0.1, anchor: .bottom).combined(with: .opacity))
            }

            if let sword {
                PixelSword(blade: Color(red: 0.75, green: 0.85, blue: 0.95))
                    .rotationEffect(swordTilt, anchor: .bottom)
                    .position(sword)
                    .gesture(
                        DragGesture(coordinateSpace: .named("arena"))
                            .onChanged { value in
                                self.sword = value.location
                                swordTilt = .degrees(max(-70, min(70, value.velocity.width / 25)))
                                let fast = hypot(value.velocity.width, value.velocity.height) > 700
                                if fast, Self.pebble.insetBy(dx: -12, dy: -12).contains(value.location) { hit() }
                            }
                            .onEnded { _ in withAnimation(.spring(duration: 0.35, bounce: 0.6)) { swordTilt = .zero } }
                    )
                    .transition(.scale(scale: 0.1).combined(with: .opacity))
                    .accessibilityLabel("Your sword")
            }

            Text(caption)
                .font(.interface(.subheadline))
                .foregroundStyle(.secondary)
                .frame(width: 320)
                .offset(y: 240)
                .contentTransition(.numericText())
        }
        .frame(width: 320, height: 280, alignment: .topLeading)
        .coordinateSpace(.named("arena"))
        .padding()
        // The easter egg runs for five minutes from when it was found.
        .task {
            try? await Task.sleep(for: .seconds(300))
            dismiss()
        }
    }

    private var caption: String {
        switch (sword, hits) {
        case (nil, _): "You found Pebble. It's busy shipping SakuraCord. Tap it."
        case (_, 0): "Drag your sword anywhere. Swing it at Pebble."
        default: "Pebble is fighting back! Hits: \(hits)"
        }
    }

    /// Pebble rocks from the blow, draws its own sword if it hasn't, and swings back.
    private func hit() {
        guard jolt == 0 else { return }
        hits += 1
        withAnimation(.spring(duration: 0.3, bounce: 0.5)) { pebbleArmed = true }
        jolt = 1
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            jolt = -1
            withAnimation(.spring(duration: 0.25, bounce: 0.4)) { pebbleSwing = .degrees(55) }
            try? await Task.sleep(for: .milliseconds(160))
            jolt = 0
            withAnimation(.spring(duration: 0.5, bounce: 0.5)) { pebbleSwing = .degrees(-30) }
        }
    }

    /// VS Code's dark theme on the laptop's screen: activity bar, editor, blue status bar and a blinking cursor.
    private func drawEditor(_ fill: (Int, Int, Int, Color) -> Void, typed: Int) {
        let (left, top, width) = (26, 5, 19)
        for row in top..<top + 11 { fill(left, row, width, Color(red: 0.12, green: 0.12, blue: 0.12)) }
        for row in top..<top + 10 { fill(left, row, 2, Color(red: 0.2, green: 0.2, blue: 0.2)) }
        fill(left, top + 1, 1, .white.opacity(0.7))
        fill(left, top + 10, width, Color(red: 0, green: 0.48, blue: 0.8))
        var remaining = typed
        for (index, line) in Self.code.enumerated() {
            let shown = min(line.length, max(remaining, 0))
            remaining -= line.length
            let start = left + 3 + line.indent * 2
            if shown > 0 { fill(start, top + 1 + index, shown, line.color) }
            if remaining < 0 {
                if typed % 8 < 5 { fill(start + shown, top + 1 + index, 1, .white) }
                return
            }
        }
    }
}

/// A little pixel sword, hilt at the bottom so it swings from the hand.
private struct PixelSword: View {
    let blade: Color
    private static let art = ["..b..", ".bbb.", ".bwb.", ".bwb.", ".bwb.", ".bwb.", ".bwb.", ".bwb.", "ggggg", "..h..", "..h..", ".ggg."]

    var body: some View {
        Canvas { context, _ in
            for (row, line) in Self.art.enumerated() {
                for (column, key) in line.enumerated() {
                    let color: Color? = switch key {
                    case "b": blade
                    case "w": .white
                    case "g": Color(red: 0.85, green: 0.65, blue: 0.2)
                    case "h": Color(red: 0.45, green: 0.28, blue: 0.15)
                    default: nil
                    }
                    if let color { context.fill(Path(CGRect(x: column * 4, y: row * 4, width: 4, height: 4)), with: .color(color)) }
                }
            }
        }
        .frame(width: 20, height: 48)
    }
}
