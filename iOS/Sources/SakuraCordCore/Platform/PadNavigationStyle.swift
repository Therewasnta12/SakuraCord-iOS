import SakuraCordModels
import SwiftUI
import UIKit

/// Where the phone's navigation lives: the sidebar, or a bar along the bottom.
enum PadNavigationLayout: String, CaseIterable, Identifiable {
    case classic, tabs

    static let storageKey = "pad.navigationLayout"
    /// The height the floating server switcher takes above the bottom bar.
    static var switcherHeight: CGFloat { 30 + PadStripMarker.tileWidth }

    var id: Self { self }
    var title: LocalizedStringKey { self == .classic ? "Default" : "Tabs V2" }
    static var isTabs: Bool { UserDefaults.standard.string(forKey: storageKey) == tabs.rawValue }
}

/// How a phone moves between the channel list and a conversation.
enum PadNavigationStyle: String, CaseIterable, Identifiable {
    /// The channel list pushes the conversation, with a back button.
    case stack
    /// The conversation slides aside to reveal the channel list beneath it.
    case drawer

    static let storageKey = "pad.navigationStyle"

    /// A long spring: a short one threw the card across in about 100 ms. No bounce, which would bare the window behind.
    static let drawerAnimation = Animation.spring(duration: 0.5, bounce: 0)

    /// Runs `open` once the chat has loaded, or after a moment, so a page doesn't slide in empty.
    @MainActor static func open(_ model: AppModel, showing channelID: ChannelID?, _ open: @escaping @MainActor () -> Void) {
        let layout = PadLayout.forModel(model)
        layout.pendingOpen?.cancel()
        layout.pendingOpen = Task {
            let deadline = ContinuousClock.now + .milliseconds(300)
            while let channelID, model.selectedChannelID != channelID || model.isLoadingMessages, ContinuousClock.now < deadline {
                guard (try? await Task.sleep(for: .milliseconds(16))) != nil else { return }
            }
            guard !Task.isCancelled else { return }
            open()
        }
    }

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .stack: "Back Button"
        case .drawer: "Slide-Out Drawer"
        }
    }

    /// The back-button style pushes whichever channel is selected, so a server's tile opens its
    /// channel list; the drawer keeps the list in front and the last channel ready beneath it.
    static var opensServersOnList: Bool {
        UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .drawer == .stack
    }
}

/// The phone's own Appearance settings, ahead of the shared ones.
struct PadAppearanceSections: View {
    @AppStorage(PadNavigationStyle.storageKey) private var style = PadNavigationStyle.drawer
    @AppStorage(PadNavigationLayout.storageKey) private var layout = PadNavigationLayout.classic
    /// SakuraCordOnboardingStore's flag; that store is in the app target, which this module cannot see.
    @AppStorage("dev.sakuracord.setup-pending") private var setupPending = false

    var body: some View {
        Section {
            Picker("Navigation style", selection: $layout) {
                ForEach(PadNavigationLayout.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .padSettingsAnchor(.padNavigationLayout)
            Picker("Channel list", selection: $style) {
                ForEach(PadNavigationStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .padSettingsAnchor(.padChannelList)
        } header: {
            Text("Navigation")
        } footer: {
            if layout == .tabs, style == .stack {
                Text("Servers, Messages and Notifications sit in a bar at the bottom.")
            } else {
                Text("With the drawer, swipe right or tap \(Image(systemName: "line.3.horizontal")) to show your servers and channels.")
            }
        }
        Section {
            Button("Run Setup Again at Next Launch") { setupPending = true }
                .disabled(setupPending)
        }
    }
}

/// Lays the workspace over the channel list and slides it aside to reveal the list,
/// carrying the conversation's toolbar with it.
struct PadDrawerHost<Sidebar: View>: ViewModifier {
    let model: AppModel
    @Binding var compactColumn: NavigationSplitViewColumn
    @ViewBuilder let sidebar: Sidebar
    @AppStorage(PadNavigationStyle.storageKey) private var style = PadNavigationStyle.drawer
    @State private var dragOffset: CGFloat = 0
    @GestureState private var isDragging = false
    @State private var prefetchTask: Task<Void, Never>?

    /// The strip of conversation left showing while the drawer is open.
    private static var peekWidth: CGFloat { 56 }

    func body(content: Content) -> some View {
        let usesDrawer = style == .drawer
        Group {
            if usesDrawer {
                drawer(content)
            } else {
                content
            }
        }
        .modifier(PadProfileCard(model: model))
        .onChange(of: usesDrawer, initial: true) { _, usesDrawer in
            compactColumn = usesDrawer ? .detail : .sidebar
            // The app opens on the list to pick from, unless a launch restores a conversation below.
            PadLayout.forModel(model).drawerIsOpen = usesDrawer
        }
        .onChange(of: PadLayout.forModel(model).opensRestoredConversation, initial: true) { _, opens in
            guard opens else { return }
            PadLayout.forModel(model).opensRestoredConversation = false
            compactColumn = .detail
            setOpen(false)
        }
        // A conversation left behind keeps its composer's focus, and with it the keyboard.
        .onChange(of: model.openThread?.id) { endEditing() }
        .onChange(of: compactColumn) { old, new in
            endEditing()
            // Back-button style: the list reopens with the channel still selected, and picking that same row again
            // would change nothing, so the conversation could not be reopened without choosing another first.
            if !usesDrawer, old == .detail, new == .sidebar { model.selectedChannelID = nil }
        }
        // UIKit hands the keyboard back to the composer when the app returns, even with the drawer open over it.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if PadLayout.forModel(model).drawerIsOpen { endEditing() }
        }
        // A drag the system cancels never reaches onEnded, which would leave the card and toolbar part-way across.
        .onChange(of: isDragging) { _, dragging in
            if !dragging, dragOffset != 0 { setOpen(PadLayout.forModel(model).drawerIsOpen) }
        }
        .onChange(of: PadLayout.forModel(model).drawerIsOpen, initial: true) { _, isOpen in
            withAnimation(PadNavigationStyle.drawerAnimation) { syncToolbar(open: isOpen) }
            prefetchTask?.cancel()
            guard isOpen else { return }
            PadLayout.forModel(model).pendingOpen?.cancel()
            endEditing()
            // Starting the requests during the spring's first frames caused a hitch; wait for it to settle.
            // A close or reopen cancels the wait, so only the latest opening starts them.
            prefetchTask = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                PadHistoryPrefetch.forModel(model).start(model: model)
            }
        }
        // Channels & Roles and the server guide are pages, not channels: picking one should reveal it too.
        .onChange(of: model.guildWorkspacePage) { _, page in
            if page != nil { close() }
        }
        .onChange(of: model.selectedChannelID) { _, channelID in
            endEditing()
            let layout = PadLayout.forModel(model)
            defer { layout.restoredChannelID = nil }
            if let channelID, channelID != layout.restoredChannelID {
                PadNavigationStyle.open(model, showing: channelID) {
                    close()
                    // The split view only reports a push it made itself, so say that the conversation is showing.
                    if !usesDrawer { compactColumn = .detail }
                }
            }
        }
    }

    private func drawer(_ content: Content) -> some View {
        GeometryReader { geometry in
            let layout = PadLayout.forModel(model)
            let openOffset = max(0, geometry.size.width - Self.peekWidth)
            let offset = Self.rubberBanded((layout.drawerIsOpen ? openOffset : 0) + dragOffset, within: openOffset)
            let progress = openOffset > 0 ? min(1, max(0, offset / openOffset)) : 0
            ZStack(alignment: .leading) {
                NavigationStack { sidebar }
                    // The list and server rail stay full height under the keyboard instead of ending above it.
                    .ignoresSafeArea(.keyboard)
                    .frame(width: openOffset)
                    .opacity(progress > 0 ? 1 : 0)

                // The card carries the theme itself rather than showing the window's through it.
                content
                    .modifier(PadDrawerCardBackground(model: model, progress: progress))
                    .overlay {
                        Color.black.opacity(0.3 * progress)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .allowsHitTesting(layout.drawerIsOpen)
                            .onTapGesture(perform: close)
                    }
                    .clipShape(.rect(cornerRadius: progress > 0 ? 44 : 0, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 44, style: .continuous)
                            .strokeBorder(.white.opacity(0.45 * progress), lineWidth: 1.5)
                            .ignoresSafeArea()
                    }
                    .offset(x: offset)
                    .ignoresSafeArea()
                    .simultaneousGesture(dragGesture(openOffset: openOffset, isOpen: layout.drawerIsOpen))
            }
        }
    }

    /// The window's toolbar items live outside the card, so they are told where it rests or is dragged to.
    private func syncToolbar(open isOpen: Bool, dragging translation: CGFloat? = nil) {
        let layout = PadLayout.forModel(model)
        let travel = UIScreen.appBounds.width - Self.peekWidth
        let offset = Self.rubberBanded((isOpen ? travel : 0) + (translation ?? 0), within: travel)
        layout.drawerOffset = offset
        layout.drawerProgress = min(1, max(0, offset / travel))
    }

    /// Past either end the card keeps following the finger with growing resistance, and springs back on release.
    private static func rubberBanded(_ raw: CGFloat, within limit: CGFloat) -> CGFloat {
        let overshoot = raw < 0 ? -raw : max(0, raw - limit)
        guard overshoot > 0, limit > 0 else { return raw }
        let stretched = (1 - 1 / (overshoot * 0.55 / limit + 1)) * limit
        // Nothing sits behind the card on the left, so a short stretch keeps the bare window from showing.
        return raw < 0 ? -min(stretched, 24) : limit + stretched
    }

    /// Only a mostly horizontal drag moves the drawer, so the timeline still scrolls.
    private func dragGesture(openOffset: CGFloat, isOpen: Bool) -> some Gesture {
        DragGesture(minimumDistance: 24)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                guard !PadLayout.forModel(model).isPagingAttachments else {
                    // The drawer may have moved before the stack claimed the drag.
                    if dragOffset != 0 { setOpen(isOpen) }
                    return
                }
                // With the drawer closed a leftward drag is a message's reply swipe, not a pull on the screen.
                guard abs(value.translation.width) > abs(value.translation.height) * 1.5,
                      isOpen || value.translation.width > 0 else { return }
                PadLayout.forModel(model).pendingOpen?.cancel()
                dragOffset = value.translation.width
                syncToolbar(open: isOpen, dragging: dragOffset)
            }
            .onEnded { value in
                // A drag that never moved the drawer belonged to something else, such as a stack of attachments.
                guard dragOffset != 0 else { return }
                // The offset settles in the same animation as the drawer, not by snapping back first.
                let isHorizontal = abs(value.translation.width) > abs(value.translation.height) * 1.5
                let projected = (isOpen ? openOffset : 0) + value.predictedEndTranslation.width
                let opens = isHorizontal ? projected > openOffset / 2 : isOpen
                // A released drag hands its speed to a spring, so the card carries on instead of restarting from rest.
                let remaining = (opens ? openOffset : 0) - ((isOpen ? openOffset : 0) + dragOffset)
                let velocity = isHorizontal && abs(remaining) > 1 ? min(10, max(0, value.velocity.width / remaining)) : 0
                setOpen(opens, animation: .interpolatingSpring(duration: 0.45, bounce: 0, initialVelocity: velocity))
            }
    }

    private func close() { setOpen(false) }

    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func setOpen(_ isOpen: Bool, animation: Animation = PadNavigationStyle.drawerAnimation) {
        withAnimation(animation) {
            PadLayout.forModel(model).drawerIsOpen = isOpen
            dragOffset = 0
            syncToolbar(open: isOpen)
        }
    }
}

/// The conversation card is opaque at rest and fully open, and liquid glass in between so the list shows through,
/// turning more solid the further it is dragged.
private struct PadDrawerCardBackground: ViewModifier {
    let model: AppModel
    let progress: CGFloat

    func body(content: Content) -> some View {
        // Fades in over the first stretch, so a drag doesn't start with a flash from solid to glass.
        let glass = (1 - progress) * min(1, progress * 8)
        content
            .background {
                // The wallpaper alone fills the card, keyboard area included; the theme shows only without one.
                if let channelID = model.selectedChannel?.id,
                   let wallpaper = model.chatWallpaperSettings.resolvedWallpaper(for: channelID)
                {
                    ChatWallpaperBackground(
                        wallpaper: wallpaper,
                        appearance: model.chatWallpaperSettings.resolvedAppearance(for: channelID)
                    )
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(1 - glass)
                } else {
                    SakuraCordThemeBackground()
                        .compositingGroup()
                        .opacity(1 - glass)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background {
                if glass > 0 {
                    // Fades in over the drag's first stretch, then stays opaque beneath the fading theme;
                    // fading both through partial opacity let the black window show through mid-transition.
                    Rectangle().fill(.clear).glassEffect(.regular, in: .rect).opacity(min(1, progress * 8)).ignoresSafeArea()
                }
            }
            .containerBackground(.clear, for: .navigation)
    }
}

/// In the drawer style the conversation has no channel list to go back to; it opens the drawer instead.
struct PadDrawerDetailChrome: ViewModifier {
    let model: AppModel
    @AppStorage(PadNavigationStyle.storageKey) private var style = PadNavigationStyle.drawer

    func body(content: Content) -> some View {
        // Much of the conversation is native views that SwiftUI transitions can't reach, so the
        // whole page slides in from the trailing edge whenever a different destination opens.
        // Opening a thread or guide page slides in from the trailing edge; backing out of one slides in from the leading edge.
        let presentation = model.workspacePresentation
        let isPaneOpen = presentation.primary == .fullWidthThread || presentation.paneSideConversation != nil
        let slide = pageDirection.start(channelID: model.selectedChannelID, isPaneOpen: isPaneOpen)
        // A row opens by sliding the card shut, and a second slide inside it reads as a jolt.
        let isCardMoving = pageDirection.isCardMoving(drawerIsOpen: PadLayout.forModel(model).drawerIsOpen)
        let start = isCardMoving || !model.animates(.sidebar) ? 0 : slide
        return chrome(content).toolbarBackgroundVisibility(.hidden, for: .navigationBar).scrollEdgeEffectHidden(true, for: .top).keyframeAnimator(initialValue: CGFloat.zero, trigger: Destination(channelID: model.selectedChannelID, requests: model.isMessageRequestsPresented, isPaneOpen: isPaneOpen)) { page, x in
            // No fade: partial opacity makes the glass-heavy page render offscreen every frame.
            page.offset(x: x)
        } keyframes: { _ in
            MoveKeyframe(start)
            // Holds while the new conversation lays out, so its first heavy frame doesn't eat the spring's start.
            LinearKeyframe(start, duration: 0.05)
            SpringKeyframe(0, duration: 0.35)
            // The spring is cut off before it settles, which left the page a few points short and the theme showing.
            LinearKeyframe(0, duration: 0.1)
        }
    }

    private var closePane: (() -> Void)? {
        switch model.workspacePresentation.supplementaryPane {
        case .memberInspector: model.toggleMemberInspector
        case .messageSearch: model.dismissMessageSearch
        case .sideConversation, nil: nil
        }
    }

    /// A thread or forum post goes back to the channel or forum it came from, not to the channel list.
    private static func showsThreadBack(_ model: AppModel) -> Bool {
        let presentation = model.workspacePresentation
        // A guide page's text runs full width under the bar and would sit beneath this button; its own bar button closes it.
        if case .guideResource? = presentation.paneSideConversation { return false }
        return presentation.primary == .fullWidthThread || presentation.paneSideConversation != nil
    }

    /// The buttons at the bar's leading edge, which the workspace titlebar keeps its titles clear of.
    static func leadingBarItems(_ model: AppModel) -> Int {
        switch model.workspacePresentation.supplementaryPane {
        case .memberInspector, .messageSearch: 1
        case .sideConversation, nil: !PadNavigationStyle.opensServersOnList && showsThreadBack(model) ? 2 : 1
        }
    }

    @State private var pageDirection = PageDirection()

    /// Remembers what the page showed last, so closing a thread or guide page (same channel, pane gone) can slide back
    /// from the leading edge while every other change still slides in from the trailing one.
    private final class PageDirection {
        private var channelID: ChannelID?
        private var isPaneOpen = false
        private var isBackward = false
        private var wasDrawerOpen = false
        private var drawerClosedAt: ContinuousClock.Instant?

        /// Server rows select the channel before the drawer closes; Messages rows close it first and select a moment later.
        func isCardMoving(drawerIsOpen: Bool) -> Bool {
            if wasDrawerOpen, !drawerIsOpen { drawerClosedAt = .now }
            wasDrawerOpen = drawerIsOpen
            return drawerIsOpen || drawerClosedAt.map { ContinuousClock.now - $0 < .seconds(0.55) } ?? false
        }

        func start(channelID: ChannelID?, isPaneOpen: Bool) -> CGFloat {
            if channelID != self.channelID || isPaneOpen { isBackward = false }
            else if self.isPaneOpen { isBackward = true }
            self.channelID = channelID
            self.isPaneOpen = isPaneOpen
            return isBackward ? -80 : 80
        }
    }

    private struct Destination: Equatable {
        let channelID: ChannelID?
        let requests: Bool
        let isPaneOpen: Bool
    }

    /// The media viewer covers the conversation below the bar, whose title and buttons would sit over its own.
    private var barVisibility: Visibility {
        PadLayout.forModel(model).drawerIsOpen || model.mediaViewerPresentation != nil ? .hidden : .automatic
    }

    @ViewBuilder private func chrome(_ content: Content) -> some View {
        // The member list and search results cover a phone's conversation, so they take the leading item to close.
        if let close = closePane {
            content
                .navigationBarBackButtonHidden()
                .toolbarVisibility(barVisibility, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left", action: close)
                    }
                }
        } else if style == .drawer {
            // Some bar items float in a layer of their own that the sliding conversation leaves behind.
            content
                .navigationBarBackButtonHidden()
                .toolbarVisibility(barVisibility, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Servers and Channels", systemImage: "line.3.horizontal") {
                            withAnimation(PadNavigationStyle.drawerAnimation) {
                                PadLayout.forModel(model).drawerIsOpen = true
                            }
                        }
                    }
                    // Beside the menu button, as a bar button of the same size, so it never sits over the page's text.
                    if Self.showsThreadBack(model) {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Back", systemImage: "chevron.left", action: { model.closeSideConversation() })
                        }
                    }
                }
        } else {
            content
                .toolbarVisibility(barVisibility, for: .navigationBar)
        }
    }
}

/// The shapes the default input bar can take.
nonisolated enum PadComposerStyle: String, CaseIterable, Identifiable {
    case standard, compact, expanded, floating

    static let storageKey = "pad.composerStyle"
    /// The switch this setting replaced; still read for anyone who had turned it on.
    private static let connectedKey = "pad.connectedComposer"

    var id: Self { self }

    static var current: Self {
        UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init(rawValue:))
            ?? (UserDefaults.standard.bool(forKey: connectedKey) ? .standard : .floating)
    }

    var title: String { rawValue.capitalized }

    var detail: String {
        switch self {
        case .standard: "One conventional box with the buttons inside."
        case .compact: "Smaller pieces that leave more room for the chat."
        case .expanded: "A roomy text field with the controls on their own row."
        case .floating: "Separate buttons and text field floating over the chat."
        }
    }
}

enum PadTypingStyle {
    static let classicKey = "settings.chat.classicTypingIndicator"
}

struct PadTypingStyleRow: View {
    @AppStorage(PadTypingStyle.classicKey) private var classic = false

    var body: some View {
        Picker(selection: $classic) {
            Text("Bubble").tag(false)
            Text("Classic").tag(true)
        } label: {
            Text("Typing indicator")
            Text("The bubble shows only in chats that use message bubbles.")
        }
        .padSettingsAnchor(.padTypingStyle)
    }
}

struct PadComposerStylePicker: View {
    @AppStorage(PadComposerStyle.storageKey) private var style = PadComposerStyle.current

    var body: some View {
        Picker(selection: $style) {
            ForEach(PadComposerStyle.allCases) { Text($0.title).tag($0) }
        } label: {
            Text("Layout")
            Text(style.detail)
        }
        .pickerStyle(.menu)
    }
}

/// The server strip's selection and unread marker, under the icon where the rail has it at the side.
struct PadStripMarker: View {
    let isSelected: Bool
    var isUnread = false

    /// One width for every tile in the strip, so servers, folders and the actions after them are evenly spaced.
    static var tileWidth: CGFloat { InterfaceScale.metric(60) }
    /// Keeps a mention count above the marker, where the rail's side marker leaves it room to hang lower.
    static let badgeOffset: CGFloat = 1

    var body: some View {
        Capsule()
            .fill(.primary)
            .frame(width: isSelected ? 24 : isUnread ? 8 : 0, height: 4)
            .animation(.snappy, value: isSelected)
            .animation(.snappy, value: isUnread)
            .offset(y: 6)
            .accessibilityHidden(true)
    }
}
