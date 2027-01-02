import AppIntents
import AppKit
import AVFoundation
import DiscordProtocol
import SakuraCordLiveActivityKit
import SakuraCordModels
import SwiftUI
import UserNotifications

/// iPadOS entry point. The workspace is the macOS RootView; the Settings scene,
/// which iPadOS does not have, is presented as a sheet of the same SettingsView.
@main
struct SakuraCordApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastWebCheck = Date.distantPast
    @State private var model: AppModel
    private let appDelegate: AppDelegate

    init() {
        _ = NSApplication.shared
        // The default category silences other apps' music as soon as the app plays any sound or video, such as a sent GIF.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        Self.removeAbandonedTemporaryFiles()
        DiagnosticsPreferences.restore()
        let configuration = AppLaunchConfiguration(arguments: ProcessInfo.processInfo.arguments)
#if DEBUG
        let mockProvider = configuration.mode == .offlineTesting ? PadPerformanceBenchmark.makeProvider(configuration) : nil
#else
        let mockProvider = configuration.mode == .offlineTesting ? MockChatProvider() : nil
#endif
        appDelegate = AppDelegate()
        let notificationPreferences = NotificationPreferences()
        let appModel = AppModel(
            launchMode: configuration.mode,
            awaitsOfflineSignIn: configuration.includesSignInFixture,
            hasSavedAccountsAtLaunch: configuration.mode == .normal
                && UserDefaultsSavedAccountStore.shared.hasSavedAccounts,
            provider: mockProvider,
            notificationService: MacNativeNotificationService(
                deliversNotifications: configuration.mode != .offlineTesting
            ),
            soundPlayer: configuration.mode == .offlineTesting
                ? NoopAppSoundPlayer() : MacAppSoundPlayer(notificationPreferences: notificationPreferences),
            notificationPreferences: notificationPreferences
        )
        appModel.inspectorVisibility = GeneralWindowRestorationStore.shared.loadInspectorVisibility()
        AppAppearanceController.shared.apply(appModel.appearanceSettings.colorScheme)
        InterfaceScale.shared.update(appModel.appearanceSettings.interfaceSize)
        _model = State(initialValue: appModel)
        UNUserNotificationCenter.current().delegate = appDelegate.notificationCenterDelegate
        // Here rather than in a window, so a Live Activity button that launches the app in the background finds the controller.
        LiveActivityManager.shared.start(model: appModel)
        CallKitController.shared.start(model: appModel)
        // Siri and Shortcuts can launch the app with no window, and a window is what otherwise starts the session.
        let delegate = appDelegate
        AppDependencyManager.shared.add(dependency: { @MainActor in
            await delegate.startSession(for: appModel)
            return appModel
        })
        ConversationSpotlightIndex.start(model: appModel)
        MessageSpotlightIndex.start(model: appModel)
        AppleMusicPresence.shared.start(model: appModel)
        FocusSync.shared.start(model: appModel)
        NSApp.textKeyEquivalentHandler = { [weak appModel] event in
            guard let appModel, let chord = KeyboardShortcutChord(event: event),
                  let action = KeyboardShortcutAction.allCases.first(where: {
                      KeyboardShortcutSettingsStore.shared.shortcut(for: $0) == chord
                  }),
                  appModel.keyboardShortcutActionIsEnabled(action)
            else { return false }
            appModel.performKeyboardShortcutAction(action)
            return true
        }
    }

    /// Uploads, previews and signed updates are cleaned up by the code that made them, which a killed app never runs.
    /// Moving everything aside first means the deletion cannot reach a file made by this launch.
    private static func removeAbandonedTemporaryFiles() {
        let manager = FileManager.default
        let root = manager.temporaryDirectory
        // Without an App Group, running Live Activities read their pictures from here.
        let kept = ActivityAssetStore.directory.lastPathComponent
        // The system keeps files of its own here too.
        let names = ((try? manager.contentsOfDirectory(atPath: root.path())) ?? [])
            .filter { $0 != kept && !$0.hasPrefix("com.apple.") }
        guard !names.isEmpty else { return }
        let abandoned = root.appending(path: "Abandoned-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? manager.createDirectory(at: abandoned, withIntermediateDirectories: true)
        for name in names { try? manager.moveItem(at: root.appending(path: name), to: abandoned.appending(path: name)) }
        Task.detached(priority: .background) { try? FileManager.default.removeItem(at: abandoned) }
    }

    var body: some Scene {
        WindowGroup("SakuraCord", id: "main") {
            PadWindowRoot(primary: model, appDelegate: appDelegate)
                // Every scroll view, Settings included, fades into a progressive blur at its edges unless it picks its own style.
                .scrollEdgeEffectStyle(.soft, for: .all)
                .scrollIndicators(.hidden)
                .modifier(PadNewYearSplash())
        }
        .commands {
            SakuraCordCommands(updateController: appDelegate.updateController, model: model)
        }
        .backgroundTask(.appRefresh(PadReleaseWatcher.taskIdentifier)) {
            await PadReleaseWatcher.schedule()
            // Alongside, because the mention refresh uses most of the background window.
            async let announcements: Void = PadAnnouncements.check()
            await appDelegate.refreshMentions(for: model)
            await PadReleaseWatcher.notifyIfNewer()
            await announcements
            await FocusSync.shared.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // Closing Control Center or a system alert also lands here, so the two web checks are spaced out.
                let checksWeb = Date.now.timeIntervalSince(lastWebCheck) > 300
                if checksWeb {
                    // Before the terms are accepted the announcement check does nothing, so the next activation must retry.
                    if !SakuraCordOnboardingStore.needsLegalAcknowledgement { lastWebCheck = .now }
                    Task { await PadAnnouncements.check() }
                }
                Task {
                    if checksWeb { await PadReleaseWatcher.notifyIfNewer() }
                    await PadSigning.scheduleReminder()
                    PadBuiltInSigner.shared.runAutomaticIfDue()
                }
            }
            if phase == .background {
                // Conversations may have changed, or an account signed in, since Siri last learned their names.
                SakuraCordShortcuts.updateAppShortcutParameters()
                Task { await PadReleaseWatcher.schedule() }
                NativeTimelineMediaStore.shared.releaseOffscreenMedia()
            }
        }
    }
}

final class AppDelegate: NSObject {
    private(set) static weak var current: AppDelegate?
    let updateController = AppUpdateController()
    let notificationCenterDelegate = SakuraCordNotificationCenterDelegate()
    weak var model: AppModel?
    private var sessionStartTask: Task<Void, Never>?

    override init() {
        super.init()
        Self.current = self
    }

    func startSession(for model: AppModel) async {
        self.model = model
        if sessionStartTask == nil {
            sessionStartTask = Task { await model.start() }
        }
        await sessionStartTask?.value
        // Phrases that name a conversation match nothing until Siri is told the names.
        SakuraCordShortcuts.updateAppShortcutParameters()
    }

    static let mentionCountKey = "dev.sakuracord.background-refresh.mention-count"

    /// Unread mentions and DMs of the kinds the person wants to be told about.
    static func alertableMentions(_ model: AppModel) -> Int {
        let preferences = model.notificationPreferences
        let direct = model.readState.directMessageMentions
        return (preferences.notifiesDirectMessages ? direct : 0)
            + (preferences.notifiesMentions ? model.readState.totalMentions - direct : 0)
    }

    /// Gives the Gateway most of a background refresh's ~30 seconds to catch up. Messages missed while suspended
    /// may only come back as unread counts rather than events, so a higher count is what gets announced.
    func refreshMentions(for model: AppModel) async {
        // Not awaited, so a slow cold launch cannot use up the whole window.
        Task { await startSession(for: model) }
        do { try await Task.sleep(for: .seconds(20)) } catch { return }
        // An unfinished connection would save a count too low, and old mentions would look new next time.
        guard model.connectionState == .ready, model.snapshot != nil else { return }
        let count = Self.alertableMentions(model)
        if count > UserDefaults.standard.integer(forKey: Self.mentionCountKey),
           model.notificationPreferences.isEnabled, model.currentStatus != .dnd {
            let content = UNMutableNotificationContent()
            content.title = "SakuraCord"
            content.body = count == 1 ? "You have 1 unread message for you." : "You have \(count) unread messages for you."
            content.sound = model.notificationPreferences.playsSound ? .default : nil
            let request = UNNotificationRequest(identifier: "unread-mentions", content: content, trigger: nil)
            guard (try? await UNUserNotificationCenter.current().add(request)) != nil else { return }
        }
        UserDefaults.standard.set(count, forKey: Self.mentionCountKey)
    }
}

final class SakuraCordNotificationCenterDelegate: NSObject {}

extension SakuraCordNotificationCenterDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (Int) -> Void
    ) {
        // C++ interoperability imports this NS_OPTIONS callback as Int, so the async form never matches the protocol.
        let options: UNNotificationPresentationOptions = FocusSync.mutesNotifications ? [.list] : [.banner, .list, .sound]
        completionHandler(Int(options.rawValue))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        // The async form's thunk calls UIKit's completion handler off the main thread, which crashes the scene on iOS.
        let userInfo = response.notification.request.content.userInfo
        let isLiveActivity = userInfo["liveActivityEventID"] != nil
        let isRelease = response.notification.request.identifier.hasPrefix(PadReleaseWatcher.notificationPrefix)
        let link = NotificationDeepLink(userInfo: userInfo)
        Task { @MainActor in
            if isLiveActivity {
                LiveActivityManager.shared.reconcile()
            } else if isRelease {
                SettingsNavigationRouter.shared.open(page: .softwareUpdates)
            } else if let link {
                NotificationCenter.default.post(name: .sakuracordNotificationDeepLink, object: link)
            }
            completionHandler()
        }
    }
}

/// A window of its own: each has a model, so windows can show different conversations.
private struct PadWindowRoot: View {
    let primary: AppModel
    let appDelegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel?
    @State private var window: UIWindow?
    @State private var isShowingSettings = false
    @State private var showsWhatsNew = false
    /// A Live Activity link, kept until the session has started so a cold launch still lands on it.
    @State private var pendingLink: URL?
    @State private var eventsGuildID: GuildID?
    @State private var chosenEvent: InboxScheduledEvent?

    var body: some View {
        Group {
            if let model { content(model) }
        }
        .onOpenURL { pendingLink = $0 }
        // The window's own tint also reaches sheets, menus and alerts, which SwiftUI's environment tint does not.
        .onChange(of: PadAccent.vivid, initial: true) { _, accent in window?.tintColor = UIColor(accent) }
        .onChange(of: window) { _, window in window?.tintColor = UIColor(PadAccent.vivid) }
        .background { PadWindowProbe { window = $0 } }
        .onAppear {
            PadWhatsNew.registerLaunch()
            if model == nil { model = PadWindowModels.claim(primary: primary) }
        }
    }

    private func content(_ model: AppModel) -> some View {
            RootView(model: model)
                .tint(PadAccent.vivid)
                .modifier(TranslationTaskHost(coordinator: model.translation.coordinator))
                .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
                    model.resetAllTranslations()
                }
                .focusedSceneValue(\.shortcutCommandContext, .workspace(model))
                .windowModalInputScope()
                .sheet(isPresented: $isShowingSettings) {
                    SettingsView(model: model, updateController: appDelegate.updateController)
                        .windowModalInputScope()
                        .presentationSizing(.page)
                }
                .padProfileSheet(isPresented: $showsWhatsNew) {
                    PadWhatsNewView(isPresented: $showsWhatsNew)
                }
                .onChange(of: showsWhatsNew) { _, shown in
                    if !shown { PadWhatsNew.markSeen() }
                }
                // Only someone already signed in has an update to catch up on.
                .onChange(of: model.currentUser != nil, initial: true) { _, signedIn in
                    if signedIn, model === primary, PadWhatsNew.isDue,
                       !SakuraCordOnboardingStore.needsLegalAcknowledgement { showsWhatsNew = true }
                }
                // The changelog follows the terms and privacy policy, so it waits for them.
                .onReceive(NotificationCenter.default.publisher(for: SakuraCordOnboardingStore.legalAcknowledgedNotification)) { _ in
                    if model.currentUser != nil, model === primary, PadWhatsNew.isDue { showsWhatsNew = true }
                }
                .onReceive(NotificationCenter.default.publisher(for: .padShake)) { shake in
                    guard PadBugReporter.isShakeEnabled, let scene = window?.windowScene,
                          scene === (shake.object as? UIWindow)?.windowScene else { return }
                    PadBugReporter.present(screen: PadBugReporter.screen(of: model, showsSettings: isShowingSettings), in: scene)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSOpenSettingsAction.notification)) { _ in
                    if window == nil || window?.windowScene === NSApp.keyWindow?.windowScene { isShowingSettings = true }
                }
                // A tapped update notification can launch the app, so its request may be waiting before this window exists.
                .onChange(of: SettingsNavigationRouter.shared.request?.id, initial: true) { _, request in
                    if request != nil { isShowingSettings = true }
                }
                .task {
                    AppAccentColorController.shared.start()
                    // An unanswered permission prompt must not hold the launch on the restoring backdrop.
                    Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) }
                    if model === primary {
                        appDelegate.model = model
                        await appDelegate.startSession(for: model)
                    } else {
                        await model.start()
                    }
                    await model.applyConfiguredLocalStorageLimit()
#if DEBUG
                    if model === primary { await PadPerformanceBenchmark.run(model: model) }
#endif
                }
                .task(id: pendingLink) {
                    guard let url = pendingLink, let link = LiveActivityDeepLink.parse(url),
                          let guildID = GuildID(link.guildID) else { return }
                    if model === primary { await appDelegate.startSession(for: model) }
                    if link.channelID == LiveActivityDeepLink.eventsPath {
                        model.selectGuild(guildID)
                        eventsGuildID = guildID
                    } else if let channelID = link.channelID.flatMap(ChannelID.init) {
                        model.navigate(to: guildID, linkedChannelID: channelID)
                    } else {
                        model.selectGuild(guildID)
                    }
                    pendingLink = nil
                }
                // The details open once this has closed, as two sheets cannot be up at once.
                .sheet(
                    isPresented: Binding(get: { eventsGuildID != nil }, set: { if !$0 { eventsGuildID = nil } }),
                    onDismiss: { (model.inbox.selectedEvent, chosenEvent) = (chosenEvent, nil) }
                ) {
                    if let eventsGuildID {
                        PadServerEventsView(model: model, guildID: eventsGuildID) { chosenEvent = $0; self.eventsGuildID = nil }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    NativeTimelineMediaStore.shared.releaseOffscreenMedia()
                }
                .onDisappear { PadWindowModels.release(model, primary: primary) }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    model.reportApplicationActive(phase == .active)
                    model.suspendsUnreadPresentation = phase == .background
                    // What the next background refresh compares against.
                    if phase == .background, model === primary, model.snapshot != nil {
                        UserDefaults.standard.set(AppDelegate.alertableMentions(model), forKey: AppDelegate.mentionCountKey)
                    }
                }
    }
}

/// A server's scheduled events, where tapping its Live Activity lands.
private struct PadServerEventsView: View {
    let model: AppModel
    let guildID: GuildID
    let choose: (InboxScheduledEvent) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let events = model.inbox.scheduledEvents.events
            .filter { $0.guildID == guildID && ($0.status == 1 || $0.status == 2) }
            .sorted { $0.startTime < $1.startTime }
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 12) {
                    LazyVStack(spacing: 12) {
                        ForEach(events) { event in
                            Button { choose(event) } label: {
                                PadServerEventRow(event: event)
                                    .padding(14)
                                    .contentShape(.rect)
                                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .padThemedPage()
            .overlay { if events.isEmpty { ContentUnavailableView("No Events", systemImage: "calendar") } }
            .navigationTitle("Events")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
        }
        // A part-height sheet is what makes iOS draw it as glass over the chat.
        .presentationDetents([.medium, .large])
    }
}

private struct PadServerEventRow: View {
    let event: InboxScheduledEvent

    var body: some View {
        let start = event.startTime
        let isLive = event.status == 2
        // Organisers type "." or the event's name to fill the required location.
        let location = event.location.flatMap {
            $0.contains(where: \.isLetter) || $0.contains(where: \.isNumber) ? $0 : nil
        }.flatMap { $0.localizedCaseInsensitiveCompare(event.name) == .orderedSame ? nil : $0 }
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(start.formatted(.dateTime.month(.abbreviated))).font(.caption2.weight(.semibold))
                    .textCase(.uppercase).foregroundStyle(.tint)
                Text(start.formatted(.dateTime.day())).font(.title2.weight(.semibold))
            }
            .frame(minWidth: 44)
            .padding(.vertical, 6)
            .background(.fill.tertiary, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(event.name).font(.headline).lineLimit(2)
                // Midnight starts are all-day events, so only their weekday says anything.
                Text(isLive ? "Happening Now" : start == Calendar.current.startOfDay(for: start)
                    ? start.formatted(.dateTime.weekday(.wide))
                    : start.formatted(.dateTime.weekday(.wide).hour().minute()))
                    .font(.subheadline).foregroundStyle(isLive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                if let location {
                    Text(location).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The first window uses the app's model. Later ones sign in to a session of their own
/// and stay silent, so a message doesn't notify or ring once per window.
@MainActor
private enum PadWindowModels {
    private static var isPrimaryInUse = false

    static func claim(primary: AppModel) -> AppModel {
        // A phone has one window. A scene rebuilt before the old one disappears must not get a model the Live Activity and CallKit don't observe.
        guard isPrimaryInUse, primary.launchMode == .normal, UIDevice.current.userInterfaceIdiom != .phone else {
            isPrimaryInUse = true
            return primary
        }
        let model = AppModel(
            launchMode: primary.launchMode,
            awaitsOfflineSignIn: false,
            hasSavedAccountsAtLaunch: UserDefaultsSavedAccountStore.shared.hasSavedAccounts,
            provider: nil,
            notificationService: MacNativeNotificationService(deliversNotifications: false),
            soundPlayer: NoopAppSoundPlayer(),
            notificationPreferences: NotificationPreferences()
        )
        model.inspectorVisibility = GeneralWindowRestorationStore.shared.loadInspectorVisibility()
        return model
    }

    static func release(_ model: AppModel, primary: AppModel) {
        if model === primary {
            isPrimaryInUse = false
        } else {
            let provider = model.accountSession().provider
            Task { await provider.disconnect() }
        }
    }
}

/// Reports the window, and keeps its size class regular: a compact split view shows one
/// column and takes the sidebar's state out of the app's hands.
private struct PadWindowProbe: UIViewRepresentable {
    let changed: (UIWindow?) -> Void

    func makeUIView(context _: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context _: Context) { view.changed = changed }

    final class Probe: UIView {
        var changed: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let window = window
            Task { @MainActor [weak self] in self?.changed?(window) }
        }
    }
}
