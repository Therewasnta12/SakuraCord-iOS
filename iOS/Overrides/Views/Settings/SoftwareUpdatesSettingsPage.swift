import ObjectiveC
import SwiftUI

/// Software Update in the style of the system's own page: the newest release with its notes, the choice to
/// update or re-sign, and each run's progress. The Mac page's Sparkle controls don't apply to a sideloaded app.
struct SoftwareUpdatesSettingsPage: View {
    @ObservedObject var updateController: AppUpdateController
    let state: SettingsViewState

    @Bindable private var signer = PadBuiltInSigner.shared
    @Environment(\.openURL) private var openURL
    @State private var release: PadRelease?
    @State private var releases: [PadRelease] = []
    @State private var chosenTag: String?
    @State private var failure: String?
    @State private var downgradeTarget: PadRelease?
    @State private var isChecking = false
    @State private var offersSignerSetup = false
    @State private var showsSigner = false
    private let installedTag = PadRelease.installedTag

    var body: some View {
        NavigationStack {
            SettingsPageForm(page: .softwareUpdates, state: state) {
                Section {
                    NavigationLink {
                        PadAutomaticUpdatesPage()
                    } label: {
                        LabeledContent("Automatic Updates", value: signer.isConfigured ? signer.automaticSummary : "Off")
                    }
                    if let expiration = PadSigning.expiration {
                        LabeledContent("Signed Until") {
                            Text(expiration.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(PadSigning.isDue ? .orange : .secondary)
                        }
                    }
                    // Stays after setup so the Apple ID and pairing file can be changed.
                    NavigationLink {
                        signerPage
                    } label: {
                        LabeledContent("Built-in Signer", value: signer.missingItem.map { "Needs \($0)" } ?? signer.appleID)
                    }
                }

                Section {
                    if signer.isRunning {
                        PadUpdateProgress(signer: signer)
                    } else if let release {
                        releaseRows(release)
                    } else if isChecking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Checking for Update…").foregroundStyle(.secondary)
                        }
                    }
                    if let message = signer.failure ?? failure, !signer.isRunning {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                        if signer.failure != nil, let target = signer.target {
                            Button("Try Again") { start(target, purpose: signer.purpose) }
                        }
                    }
                } footer: {
                    Text(signer.isConfigured
                        ? "Updates are signed with your Apple ID and installed over this copy. Keep your loopback VPN switched on."
                        : "Updates install through SideStore or AltStore. Set up the built-in signer to install them here.")
                }

                if !releases.isEmpty { versionNotes }

                Section {
                    // The title and enabled state stay put: swapping them for a check that ends in under a second reads as a flicker.
                    Button {
                        Task { await check() }
                    } label: {
                        HStack {
                            Text("Check for Updates")
                            Spacer()
                            if isChecking { ProgressView() }
                        }
                    }
                    .disabled(signer.isRunning)
                        .settingsControlAnchor(.checkForUpdates, state: state)
                }
            }
            .alert(
                "Downgrade to \(downgradeTarget?.title ?? "an older version")?",
                isPresented: Binding(get: { downgradeTarget != nil }, set: { if !$0 { downgradeTarget = nil } }),
                presenting: downgradeTarget
            ) { target in
                Button("Cancel", role: .cancel) {}
                Button("Downgrade", role: .destructive) {
                    // Left on, the next launch would install the newest release again.
                    signer.installsUpdatesAutomatically = false
                    start(target, purpose: .update)
                }
            } message: { _ in
                Text("""
                Older versions are not supported. Performance may be worse, the app may break or lose features, \
                and security fixes from newer releases will be missing, which can put your account and data at risk. \
                Data saved by a newer version may not work in an older one. \
                Automatic updates will be turned off so the older version stays installed.
                """)
            }
            .alert("Set Up In-App Updates?", isPresented: $offersSignerSetup) {
                Button("Not Now", role: .cancel) {}
                Button("Set Up") { showsSigner = true }
            } message: {
                Text("SideStore and AltStore couldn't be opened. SakuraCord can install updates itself once its built-in signer is set up.")
            }
            .navigationDestination(isPresented: $showsSigner) { signerPage }
            .refreshable { await check() }
            .task { await check() }
            .onChange(of: signer.finished) { _, finished in
                // A finished run has handed the new build to iOS, which replaces this copy.
                if finished != nil { Task { await check() } }
            }
        }
    }

    private var signerPage: some View {
        Form { PadBuiltInSignerSection().padSettingsRow() }
            .padThemedPage()
            .navigationTitle("Built-in Signer")
    }

    @ViewBuilder
    private func releaseRows(_ release: PadRelease) -> some View {
        let isCurrent = release.tagName == installedTag
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                PadAppIcon(size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isCurrent ? "SakuraCord is up to date" : "SakuraCord \(release.title)")
                        .font(.interface(.headline))
                    Text(isCurrent ? release.title : details(of: release))
                        .font(.interface(.subheadline))
                        .foregroundStyle(.secondary)
                    if release.fixesSecurityVulnerability { SecurityFixTag() }
                }
            }
            if !isCurrent, let notes = release.displayNotes {
                Text(notes)
                    .font(.interface(.subheadline))
                    .lineLimit(4)
            }
        }
        .padding(.vertical, 4)
        if release.displayNotes != nil {
            NavigationLink(isCurrent ? "What's New" : "Learn More") { PadChangelogPage(release: release) }
        }
        if let finished = signer.finished {
            Label(
                finished == .update ? "Update sent to iOS. SakuraCord restarts once it's installed." : "Re-signed. The new signature applies once iOS reinstalls SakuraCord.",
                systemImage: "checkmark.circle.fill"
            )
            .foregroundStyle(.green)
        }
        if !isCurrent, release.ipa != nil {
            Button(installedTag == nil ? "Install This Release" : "Update Now") { start(release, purpose: .update) }
                .bold()
        }
        if installedTag != nil, PadSigning.expiration != nil {
            Button(isCurrent ? "Re-sign Now" : "Re-sign Current Version") {
                Task {
                    guard let installedTag else { return }
                    let current = isCurrent ? release : try? await PadRelease.tagged(installedTag)
                    guard let current else { return failure = "Couldn't find the release for \(installedTag)." }
                    start(current, purpose: .resign)
                }
            }
        }
        if signer.isConfigured, let ipa = release.ipa, !isCurrent {
            Button("Install with SideStore or AltStore") { sideload(ipa) }
        }
    }

    /// The installed version, and any other release's changes from a menu.
    private var shownTag: String { chosenTag ?? installedTag ?? releases.first?.tagName ?? "" }

    private var versionNotes: some View {
        Section {
            LabeledContent("Installed", value: installedTag ?? "Development build")
            Picker("Version", selection: Binding(get: { shownTag }, set: { chosenTag = $0 })) {
                ForEach(releases, id: \.tagName) { Text($0.tagName == installedTag ? "\($0.title) (Installed)" : $0.title).tag($0.tagName) }
            }
            .pickerStyle(.menu)
            if let shown = releases.first(where: { $0.tagName == shownTag }) {
                if canDowngrade(to: shown) {
                    Button("Downgrade to \(shown.title)", role: .destructive) { downgradeTarget = shown }
                        .disabled(signer.isRunning)
                }
                PadChangelogView(release: shown)
            }
        } header: {
            Text("Release Notes")
        }
    }

    /// Releases are newest first, so an older one sits after the installed one. A build older than the list has nothing to go back to.
    private func canDowngrade(to release: PadRelease) -> Bool {
        guard release.ipa != nil,
              let installed = releases.firstIndex(where: { $0.tagName == installedTag }),
              let target = releases.firstIndex(where: { $0.tagName == release.tagName }) else { return false }
        return target > installed
    }

    private func details(of release: PadRelease) -> String {
        [
            release.publishedAt?.formatted(date: .abbreviated, time: .omitted),
            release.ipaSize.map { Int64($0).formatted(.byteCount(style: .file)) },
        ].compactMap(\.self).joined(separator: " · ")
    }

    /// The built-in signer when it's set up, otherwise SideStore or AltStore.
    private func start(_ release: PadRelease, purpose: PadBuiltInSigner.Purpose) {
        if signer.isConfigured {
            Task { await signer.install(release, purpose: purpose) }
        } else if let ipa = release.ipa {
            sideload(ipa)
        } else {
            failure = "\(release.title) has no IPA to install."
        }
    }

    private func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        // Holds the spinner long enough to read, since the check itself can finish in a blink.
        async let minimumSpinner: Void? = try? await Task.sleep(for: .milliseconds(700))
        do {
            releases = try await PadRelease.recent()
            release = releases.first
            failure = release == nil ? "No releases have been published yet." : nil
        } catch {
            failure = "Couldn't check for updates: \(error.localizedDescription)"
        }
        _ = await minimumSpinner
    }

    /// Tries each sideloader's install link in turn, then points to the built-in signer.
    private func sideload(_ ipa: URL, remaining: ArraySlice<String> = ["sidestore", "altstore"]) {
        guard let scheme = remaining.first else {
            if signer.isConfigured {
                failure = "SideStore and AltStore couldn't be opened. Use Update Now to install it here."
            } else {
                offersSignerSetup = true
            }
            return
        }
        var link = URLComponents()
        link.scheme = scheme
        link.host = "install"
        link.queryItems = [URLQueryItem(name: "url", value: ipa.absoluteString)]
        openURL(link.url!) { accepted in
            if !accepted { sideload(ipa, remaining: remaining.dropFirst()) }
        }
    }
}

/// The run in progress: the release, a checklist of stages, and the current stage's progress.
private struct PadUpdateProgress: View {
    let signer: PadBuiltInSigner

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                PadAppIcon(size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(signer.purpose == .update ? "Updating SakuraCord" : "Re-signing SakuraCord")
                        .font(.interface(.headline))
                    if let target = signer.target {
                        Text(target.title).font(.interface(.subheadline)).foregroundStyle(.secondary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(PadBuiltInSigner.Step.allCases, id: \.self) { step in
                    HStack(spacing: 10) {
                        Group {
                            if step < signer.step {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            } else if step == signer.step {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "circle").foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 20)
                        Text(step.title)
                            .foregroundStyle(step > signer.step ? .secondary : .primary)
                    }
                    .font(.interface(.subheadline))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                if let fraction = signer.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                HStack {
                    Text(signer.status ?? "Preparing…")
                    Spacer()
                    if let detail = signer.detail { Text(detail).monospacedDigit() }
                }
                .font(.interface(.caption))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Both automatic runs happen when SakuraCord is opened; iOS gives background work too little time to sign.
private struct PadAutomaticUpdatesPage: View {
    @Bindable private var signer = PadBuiltInSigner.shared

    var body: some View {
        Form {
            Section {
                Toggle("Download and Install Updates", isOn: $signer.installsUpdatesAutomatically)
                Toggle("Re-sign Every 5 Days", isOn: $signer.isAutomatic)
            } footer: {
                Text(signer.isConfigured
                    ? "SakuraCord checks when you open it. New releases are installed, and this copy is re-signed five days after it was signed, two days before it would stop opening."
                    : "Set up the built-in signer to update and re-sign automatically. Until then, you'll get a notification when a release is out.")
            }
            .disabled(!signer.isConfigured)
            .padSettingsRow()
        }
        .padThemedPage()
        .navigationTitle("Automatic Updates")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PadChangelogPage: View {
    let release: PadRelease

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    PadAppIcon(size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SakuraCord \(release.title)").font(.interface(.headline))
                        if let published = release.publishedAt {
                            Text(published.formatted(date: .long, time: .omitted))
                                .font(.interface(.subheadline))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if release.fixesSecurityVulnerability { SecurityFixTag() }
                if let notes = release.displayNotes {
                    Text(notes)
                        .font(.interface(.body))
                        .textSelection(.enabled)
                }
                Link("View on GitHub", destination: release.htmlUrl)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .padThemedPage()
        .navigationTitle("Release Notes")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// This app's own icon, as the system draws it on the Home Screen.
struct PadAppIcon: View {
    let size: CGFloat

    // The icon the bundle hands over by name is a 120 px stand-in with no eye holes, so the icon service's own rendering
    // is asked for. Should it ever stop answering, the glyph is drawn on the icon's purple instead.
    var body: some View {
        Group {
            if let icon = Self.systemIcon {
                Image(uiImage: icon).resizable()
            } else {
                LinearGradient(colors: [Color(.displayP3, red: 0.80, green: 0.68, blue: 1.0), Color(.displayP3, red: 0.66, green: 0.52, blue: 0.96)], startPoint: .top, endPoint: .bottom)
                    .overlay {
                        Image(uiImage: UIImage(named: "SakuraCordAboutLogo", in: .module, compatibleWith: nil) ?? UIImage())
                            .resizable().scaledToFit().padding(size * 0.12)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Format 10 is the iPhone Home Screen icon (60 pt), asked for at 3x.
    private static let systemIcon: UIImage? = {
        let selector = NSSelectorFromString("_applicationIconImageForBundleIdentifier:format:scale:")
        guard let id = Bundle.main.bundleIdentifier, let method = class_getClassMethod(UIImage.self, selector) else { return nil }
        typealias Fetch = @convention(c) (AnyObject, Selector, NSString, Int32, CGFloat) -> UIImage?
        return unsafeBitCast(method_getImplementation(method), to: Fetch.self)(UIImage.self, selector, id as NSString, 10, 3)
    }()
}
