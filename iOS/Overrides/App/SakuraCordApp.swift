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
    @State private var model: AppModel
    private let appDelegate: AppDelegate

    init() {
        ExceptionLog.install()
        _ = NSApplication.shared
        // The default category silences other apps' music as soon as the app plays any sound or video, such as a sent GIF.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        ComposerPromisedFileStorage.removeAbandonedFilesAtStartup()
        SharedMediaDataLoader.removeAbandonedDownloadsAtStartup()
        MediaViewerPreviewFile.removeAbandonedFilesAtStartup()
        DiagnosticsPreferences.restore()
        let configuration = AppLaunchConfiguration(arguments: ProcessInfo.processInfo.arguments)
        let mockProvider = configuration.mode == .offlineTesting ? MockChatProvider() : nil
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

    var body: some Scene {
        WindowGroup("SakuraCord", id: "main") {
            PadWindowRoot(primary: model, appDelegate: appDelegate)
                // Every scroll view, Settings included, fades into a progressive blur at its edges unless it picks its own style.
                .scrollEdgeEffectStyle(.soft, for: .all)
                .scrollIndicators(.hidden)
        }
        .commands {
            SakuraCordCommands(updateController: appDelegate.updateController, model: model)
        }
        .backgroundTask(.appRefresh(PadReleaseWatcher.taskIdentifier)) {
            await PadReleaseWatcher.schedule()
            await PadReleaseWatcher.notifyIfNewer()
            await FocusSync.shared.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await PadReleaseWatcher.notifyIfNewer()
                    await PadSigning.scheduleReminder()
                    PadBuiltInSigner.shared.runAutomaticIfDue()
                }
            }
            if phase == .background { Task { await PadReleaseWatcher.schedule() } }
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
        let release = (userInfo[PadReleaseWatcher.releaseURLKey] as? String).flatMap(URL.init(string:))
        let link = NotificationDeepLink(userInfo: userInfo)
        Task { @MainActor in
            if isLiveActivity {
                LiveActivityManager.shared.reconcile()
            } else if let release {
                await UIApplication.shared.open(release)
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
                .onReceive(NotificationCenter.default.publisher(for: NSOpenSettingsAction.notification)) { _ in
                    if window == nil || window?.windowScene === NSApp.keyWindow?.windowScene { isShowingSettings = true }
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
                }
                .task(id: pendingLink) {
                    guard let url = pendingLink, let link = LiveActivityDeepLink.parse(url),
                          let guildID = GuildID(link.guildID) else { return }
                    if model === primary { await appDelegate.startSession(for: model) }
                    if let channelID = link.channelID.flatMap(ChannelID.init) {
                        model.navigate(to: guildID, linkedChannelID: channelID)
                    } else {
                        model.selectGuild(guildID)
                    }
                    pendingLink = nil
                }
                .onDisappear { PadWindowModels.release(model, primary: primary) }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    model.reportApplicationActive(phase == .active)
                    if phase != .inactive { PadBackgroundKeepAlive.shared.setRunning(phase == .background) }
                }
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

/// UIKit's reason never reaches a crash report, because the exception dies unwinding into Swift. This reads it at the throw.
private nonisolated enum ExceptionLog {
    static let url = URL.documentsDirectory.appending(path: "last-exception.txt")
    nonisolated(unsafe) static var previous: objc_exception_preprocessor?

    static func install() {
        // Again at the next launch, in case the dying process never got its copy to the pasteboard. This runs
        // before any UI, so it works even when the app crashes as soon as it opens.
        if let report = try? String(contentsOf: url, encoding: .utf8) {
            UIPasteboard.general.string = report
            try? FileManager.default.removeItem(at: url)
        }
        previous = objc_setExceptionPreprocessor { thrown in
            // UIKit's hierarchy and consistency failures only; other exceptions are often caught and harmless.
            if let exception = thrown as? NSException, exception.name.rawValue.contains("Inconsistency") {
                let text = "\(exception.name.rawValue): \(exception.reason ?? "no reason")"
                NSLog("SakuraCord exception: %@", text)
                try? text.write(to: ExceptionLog.url, atomically: true, encoding: .utf8)
                UIPasteboard.general.string = text
            }
            return ExceptionLog.previous?(thrown) ?? thrown
        }
    }
}
