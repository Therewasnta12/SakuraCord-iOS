//! Rules for single files, run before the shared ones.
use crate::rule::{Rule, text, with};

// Messages fade in over their placeholder instead of popping in.
const SKELETON_FADE: Rule = text(
    r"(if showsLoadingSkeleton [{]\n +MessageTimelineLoadingSkeleton\(\n +bottomContentInset: bottomContentInset\n +\)\n)( +[}]\n +[}]\n)",
    r"\g<1>                    .transition(.opacity)
\g<2>        .animation(.snappy(duration: 0.25), value: showsLoadingSkeleton)
",
);

pub const FILE_RULES: &[(&str, &[Rule])] = &[
    ("MediaSaveMenu.swift", &[
        text(
            r"(    let saveToDefaultFolder: [(][)] -> Void\n)",
            r"\g<1>    var saveToPhotos: (() -> Void)?
",
        ),
        text(
            r"(        menu[.]addItem\(folderItem\)\n)",
            r#"\g<1>        if let saveToPhotos = actions.saveToPhotos {
            menu.addItem(actionItem("Save to Photos", systemImage: "photo.on.rectangle", action: saveToPhotos))
        }
"#,
        ),
    ]),
    ("SettingsCatalog+Interface.swift", &[
        text(
            r"(?s)        control\(\n            [.]replyShadow, page: [.]interface, section: [.]interfaceMessages,\n.*?\n        \),\n",
            "",
        ),
        text(
            r##"title: "Appearance""##,
            r##"title: "Chat Appearance""##,
        ),
    ]),
    ("InterfaceSettingsServices.swift", &[
        // The glass shadow is a reply style of its own, not a toggle that only works with the glass style.
        text(
            r"    case glass\n    case adaptive\n",
            r"    case glass
    case glassShadow
    case adaptive
",
        ),
        text(
            r#"(        case [.]glass: LocalizedStringResource\(\"Glass bubble\", bundle: #bundle\)\n)"#,
            r#"\g<1>        case .glassShadow: LocalizedStringResource("Glass bubble with shadow", bundle: #bundle)
"#,
        ),
        text(r"    var replyShadow = false\n", ""),
        text(
            r"        value[.]replyShadow = boolValue\([.]replyShadow\) \?\? false\n",
            r"        // The shadow used to be a toggle on the glass style.
        if boolValue(.replyShadow) == true, value.replyStyle == .glass { value.replyStyle = .glassShadow }
",
        ),
        text(
            r"preferences[.]set\([.]bool\(value[.]replyShadow\), for: [.]replyShadow\)",
            "preferences.set(.bool(false), for: .replyShadow)",
        ),
    ]),
    // A phone has far less spare storage than a Mac, so the media cache is capped at 1 GB by default
    // and the picker offers 1 GB; the cache already evicts its oldest files once it reaches the cap.
    ("StorageDownloadsSettingsServices.swift", &[
        text(
            r"(    case megabytes512 = 536_870_912\n)",
            r"\g<1>    case gigabytes1 = 1_073_741_824
",
        ),
        text("localStorageLimit: [.]gigabytes2,", "localStorageLimit: .gigabytes1,"),
    ]),
    ("SettingsPreferenceStore.swift", &[
        text(r"defaultValue: [.]integer\(2_147_483_648\)", "defaultValue: .integer(1_073_741_824)"),
        // The phone keyboard hides its Recommended bar while autocorrect is off.
        text(
            r"(id: [.](?:spellCheck|automaticCorrection),\n.*?\n.*?\n\s+defaultValue: )[.]bool\(false\)",
            r"\g<1>.bool(true)",
        ),
    ]),
    ("SharedMediaDataLoader.swift", &[
        text("defaultRemoteDiskCostLimit: Int64 = 2 [*] 1024", "defaultRemoteDiskCostLimit: Int64 = 1024"),
    ]),
    ("AppModelAccounts.swift", &[
        // Saved DM previews leave the device with their account.
        text(
            r"(        ReactionReactorPreviewCache[.]remove\(accountID: accountID\)\n)",
            r"\g<1>        PadDMPreviews.remove(accountID: accountID)
",
        ),
    ]),
    // A phone has no clicks or sounds to confirm a press, so muting and deafening tap the Taptic Engine.
    ("AppModelVoice.swift", &[
        text(
            r"(    private func setVoiceMuteAndDeafen[(]muted: Bool, deafened: Bool, sound: AppSoundEffect[)] async [{]\n)",
            r"\g<1>        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
",
        ),
        // A tap on the island runs this with the app in the background, where the cue would start a second audio engine beside the call's.
        text(
            r"(        if activeVoiceChannel != nil, voiceVideoPreferences[.]playsFeedbackSounds)( [{]\n            soundPlayer[.]play[(]sound[)])",
            r"\g<1>, UIApplication.shared.applicationState == .active\g<2>",
        ),
    ]),
    // The send button lifts a draft out of the composer; a light tap confirms the server accepted it,
    // and Siri learns who was written to. The channel is read first, since the user may have moved on by then.
    ("AppModelOutgoing.swift", &[
        with(r"(        await submitComposerMessage[(]attachments: attachments[)][.]serverConfirmation[(][)])\n", |m| format!(
            "        let channelID = selectedChannelID\n        let confirmed = {}\n        if confirmed {{\n            UIImpactFeedbackGenerator(style: .light).impactOccurred()\n            donateSend(in: channelID)\n        }}\n        return confirmed\n",
            m[1].trim(),
        )),
    ]),
    // The list's pointer monitor takes the whole touch so taps reach rows above the
    // composer's hit-test bounds; a finger dragging it scrolls the list instead.
    // shortcut: no deceleration after the finger lifts; hand drags to UIScrollView if that matters.
    ("NativePickerDocument.swift", &[
        text(
            r"(    private var pressedRowID: String[?]\n)",
            r"\g<1>    private var touchDrag: (start: CGPoint, last: CGPoint, moved: Bool)?
",
        ),
        text(r"[.]rightMouseUp, [.]scrollWheel[\]]", ".rightMouseUp, .scrollWheel, .leftMouseDragged]"),
        text(
            "(                if event[.]type == [.]leftMouseUp, self[.]releasePress)",
            r"                if event.type == .leftMouseDragged, var drag = self.touchDrag {
                    let point = event.locationInWindow
                    drag.moved = drag.moved || abs(point.y - drag.start.y) > 8
                    if drag.moved {
                        self.pressedRowID = nil
                        self.pressedView = nil
                        let maxY = max(0, self.contentSize.height - self.bounds.height)
                        self.contentOffset.y = min(maxY, max(0, self.contentOffset.y + drag.last.y - point.y))
                    }
                    drag.last = point
                    self.touchDrag = drag
                    return true
                }
                if event.type == .leftMouseUp, let drag = self.touchDrag {
                    self.touchDrag = nil
                    if drag.moved { return true }
                }
\g<1>",
        ),
        text(
            r"(                guard inside else [{] return false [}]\n)",
            r"\g<1>                if event.type == .leftMouseDown { self.touchDrag = (event.locationInWindow, event.locationInWindow, false) }
",
        ),
    ]),
    // The port credits the projects it is built on: its own repository and each one it came from.
    ("AboutSettingsServices.swift", &[
        text(
            r#"(    case source = "https://github[.]com/SakuraCordApp/SakuraCord"\n)"#,
            r#"\g<1>    case iPadPort = "https://github.com/woofbrush/SakuraCord-iPad"
    case iOSPort = "https://github.com/Therewasnta12/SakuraCord-iOS"
"#,
        ),
        text(
            r#"case [.]source: LocalizedStringResource[(]"Source", bundle: #bundle[)]"#,
            r#"case .source: LocalizedStringResource("Original Project", bundle: #bundle)
        case .iPadPort: LocalizedStringResource("iPadOS Port", bundle: #bundle)
        case .iOSPort: LocalizedStringResource("This Port", bundle: #bundle)"#,
        ),
        text("case [.]source: [.]aboutSource", "case .source, .iPadPort, .iOSPort: .aboutSource"),
    ]),
    ("AboutSettingsPage.swift", &[
        text(
            r"    private var projectLinks: some View [{]\n        Section [{]\n            ForEach[(]AboutProjectLink[.]allCases[)] [{] link in",
            r#"    @ViewBuilder
    private var projectLinks: some View {
        let sources: [AboutProjectLink] = [.source, .iPadPort, .iOSPort]
        projectLinkSection("External Links", AboutProjectLink.allCases.filter { !sources.contains($0) })
        projectLinkSection("Source", sources)
    }

    private func projectLinkSection(_ header: LocalizedStringKey, _ links: [AboutProjectLink]) -> some View {
        Section {
            ForEach(links) { link in"#,
        ),
        text(r#"Text[(]"External Links", bundle: #bundle[)]"#, "Text(header, bundle: #bundle)"),
        text(
            r#"case [.]source:\n(            Image[(]"github")"#,
            r"case .source, .iPadPort, .iOSPort:
\g<1>",
        ),
        // The logo ships as a loose PNG here, which SwiftUI's named Image does not look up.
        text(
            r#"Image[(]"SakuraCordAboutLogo", bundle: [.]module[)]"#,
            r#"Image(uiImage: UIImage(named: "SakuraCordAboutLogo", in: .module, compatibleWith: nil)!)"#,
        ),
    ]),
    // On a phone the Apps submenu opens as its own card, so it lists each app with its commands and nothing else.
    ("ApplicationCommandAppsMenu.swift", &[
        text(
            "if !sections[.]frequent[.]isEmpty [{]",
            "if UIDevice.current.userInterfaceIdiom != .phone, !sections.frequent.isEmpty {",
        ),
        text(
            r#"(\n( +))menu[.]addItem\([.]sectionHeader\(title: "Apps"\)\)"#,
            r#"\g<1>if UIDevice.current.userInterfaceIdiom != .phone { menu.addItem(.sectionHeader(title: "Apps")) }"#,
        ),
    ]),
    // The wallpaper is a background of the timeline, so it was only as tall as the space above the keyboard.
    // A screen-tall layer hangs from the timeline's top and runs on beneath the keyboard; its size no longer changes with it either.
    ("ChatWallpaperViews.swift", &[
        text(
            r"(\n        [.]ignoresSafeArea\(\)\n)(        [.]accessibilityHidden\(true\)\n    [}]\n[}]\n\n/// Decoded wallpapers)",
            r"\g<1>        .frame(height: UIScreen.appBounds.height)
\g<2>",
        ),
        // A background is centred on its view, so a layer taller than a short chat spilled up over a call above it.
        // The layer is the chat's own size, with the screen-tall wallpaper pinned to its top and hanging below.
        text(
            r"(?s)(    var body: some View [{]\n)(        if let wallpaper = model[.]chatWallpaperSettings[.]resolvedWallpaper[(]for: channelID[)] [{]\n.*?\n        [}]\n)(    [}]\n[}]\n\n/// Fills the space)",
            r"\g<1>        Color.clear.overlay(alignment: .top) {
\g<2>        }
\g<3>",
        ),
    ]),
    // A finger can't grab a 12 pt handle, and a call taller than half the screen leaves too little chat to drag it back from.
    ("DirectMessageCallOverlay.swift", &[
        text(
            "static var resizeHandleHeight: CGFloat [{] InterfaceScale[.]metric[(]12[)] [}]",
            "static var resizeHandleHeight: CGFloat { 36 }",
        ),
        text("min[(]Self[.]maximumHeight, roomAboveChat[)]", "min(Self.maximumHeight, roomAboveChat, availableHeight / 2)"),
    ]),
    ("SoundboardPickerView.swift", &[
        // Another module's struct can only be initialized through one of its own initializers.
        text(
            r"        id = sound[.]id\n        self[.]url = url\n        previewURL = nil\n        title = ([^\n]+)\n(?:        [^\n]+\n)*?        autoplaysInline = false\n",
            r"        self.init(imageID: sound.id, url: url, title: \g<1>)
        kind = .audio
",
        ),
        text(
            r"        [.]frame[(]width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric[(]420[)][)]\n",
            r"        .frame(maxWidth: .infinity, maxHeight: .infinity)
",
        ),
    ]),
    ("VoiceControlBar.swift", &[
        text(
            r"(StableReactionPickerPresenter[(]\n\s+isPresented: )([$]showSoundboard)(,)",
            r"\g<1>padPopoverBinding(\g<2>)\g<3>",
        ),
        text(
            r"(                    SoundboardPickerView[(]model: model[)]\n\s+[}]\n(\s+)[.]frame[(]maxWidth: [.]infinity, maxHeight: [.]infinity[)]\n)",
            r"\g<1>\g<2>.sheet(isPresented: padSheetBinding($showSoundboard)) { SoundboardPickerView(model: model).presentationDetents([.medium, .belowBar]) }
",
        ),
        // A phone is too narrow for the whole dock, so its last fallback wraps onto a second row instead of cutting buttons off.
        text(
            r"(                controlRow[(]showsTitles: false[)]\n                    [.]fixedSize[(]horizontal: true, vertical: false[)]\n)",
            r"\g<1>                controlRow(showsTitles: false).padding(.horizontal, InterfaceScale.metric(12))
",
        ),
        text(
            r"(    private func controlRow[(]showsTitles: Bool[)] -> some View [{]\n)        HStack[(]spacing: InterfaceScale[.]metric[(]8[)][)] [{]",
            r"\g<1>        PadWrapLayout(spacing: InterfaceScale.metric(8)) {",
        ),
        // The tinted glass washes out to grey over bright themes; hanging up stays solid red.
        text(
            r#"        [.]glassEffect[(]\n            [.]regular[.]tint[(]Color[(]hex: 0xDA373C[)][)][.]interactive[(][)],\n            in: Capsule[(][)]\n        [)]\n        [.]help[(]\"Disconnect\"[)]"#,
            r#"        .background(Color(hex: 0xDA373C), in: Capsule())
        .help("Disconnect")"#,
        ),
    ]),
    ("AppModelProfiles.swift", &[
        // Member lists open the phone's bottom card too, not the inspector beside the list.
        text(
            r"(?s)(    func selectMember[(]_ member: Member[)] [{]\n).*?(?<=\n)(    [}]\n)",
            r"\g<1>        PadLayout.forModel(self).profileRequestID = presentProfile(for: member, in: selectedGuildID, destination: .contextual)
\g<2>",
        ),
        text(
            r"(?s)(    func showInspectorProfile[(]for user: User[)] [{]\n).*?(?<=\n)(    [}]\n)",
            r"\g<1>        PadLayout.forModel(self).profileRequestID = showProfile(for: user)
\g<2>",
        ),
        // The phone has one profile surface, the bottom card; the floating expanded profile does not suit it.
        text(
            r"(?s)(    func expandProfile[(]_ presentation: ProfilePresentationState[)] [{]\n).*?(?<=\n)(    [}]\n)",
            r"\g<1>        PadLayout.forModel(self).profileRequestID = showProfile(for: presentation.member.user)
\g<2>",
        ),
    ]),
    // A read the channel list started while open is this channel's cold page.
    ("AppModelHistory.swift", &[
        text(
            r"(        [}]\n)(        bootstrapHistoryPrefetch[?][.]task[.]cancel[(][)]\n        bootstrapHistoryPrefetch = nil\n        return makeHistoryRequestTask)",
            r"\g<1>        if let task = padTakePrefetchedHistory(for: channelID, account: account) { return task }
\g<2>",
        ),
    ]),
    // A phone has no room for a request's name, time and both decisions on one line, so the decisions go beneath.
    ("MessageRequestsView.swift", &[
        text(
            r"        HStack\(spacing: InterfaceScale[.]metric\(12\)\) [{](\n            Button [{] model[.]navigate\(to: channel[.]id\) [}])",
            r"        VStack(alignment: .trailing, spacing: InterfaceScale.metric(8)) {\g<1>",
        ),
    ]),
    // The canvas repaints new content in place, out of SwiftUI's reach, so a switched list dissolves in itself.
    ("NativeMemberListCoordinator.swift", &[
        text(
            r"(            contentPreparations\[contentIdentity\] = canvas[.]preparationSnapshot\(\)\n)",
            r#"\g<1>            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.22
            scrollView.layer.add(fade, forKey: "contentChange")
"#,
        ),
    ]),
    ("FriendsView.swift", &[
        // Focusing on appear made the tab wait for the keyboard to rise before it settled; a phone focuses on tap.
        text(
            r"        [.]onAppear [{] focusedField = [.]username [}]\n",
            r"        .onAppear { if UIDevice.current.userInterfaceIdiom != .phone { focusedField = .username } }
",
        ),
        // A phone shows the person first; their card's Message button opens the chat.
        text(
            r"(                guard let row = model[.]friends[.]row\(for: member[.]id\) else [{] return [}]\n)(                if row[.]relationship[.]type == [.]friend [{])",
            r"\g<1>                if row.relationship.note == nil || model.friends.revealedRequestIDs.contains(row.id) {
                    return model.padShowProfile(row.user)
                }
\g<2>",
        ),
        text(
            r"(        [.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity\)\n)(        [.]onAppear [{] model[.]loadRelationshipsIfNeeded)",
            r"\g<1>        .safeAreaInset(edge: .top, spacing: 0) { PadFriendsSectionBar(model: model) }
        .overlay(alignment: .bottom) { if UIDevice.current.userInterfaceIdiom == .phone { PadEdgeBlur(edge: .bottom).frame(height: 44).ignoresSafeArea(edges: .bottom) } }
\g<2>",
        ),
        // The list insets itself below the toolbar only, so under the phone's section bar its first rows were hidden.
        // It still runs to the screen's bottom edge, where rows blur out instead of being cut above the home indicator.
        text(
            r"        [.]ignoresSafeArea\([.]container, edges: [.]top\)\n(        [.]overlay [{]\n            if projection[.]count == 0)",
            r"        .ignoresSafeArea(.container, edges: UIDevice.current.userInterfaceIdiom == .phone ? .bottom : [])
\g<1>",
        ),
    ]),
    // Interactive glass lights up the whole field under any tap, so the reply header's X flashed the entire composer.
    ("ComposerChromeLayout.swift", &[
        // Only the default bar follows the screen's corners; legacy keeps its own fixed radius.
        text(
            r"in: RoundedRectangle\(cornerRadius: ChatChromeMetrics[.]composerMinimumCornerRadius",
            "in: RoundedRectangle__KEEP(cornerRadius: ChatChromeMetrics.composerMinimumCornerRadius",
        ),
        text(
            r"[.]regular[.]interactive\(\),(\n *in: RoundedRectangle\(cornerRadius: ChatChromeMetrics[.]composerCornerRadius)",
            r".regular,\g<1>",
        ),
        // Setup previews a style without choosing it.
        text(
            r"(    let appearance: ComposerBarAppearance\n)",
            r"    var padStyle: PadComposerStyle? = nil
\g<1>",
        ),
        // The standard and expanded styles draw one box around the buttons and the field.
        text(
            r"(    var body: some View [{]\n)",
            r"    @AppStorage(PadComposerStyle.storageKey) private var storedStyle = PadComposerStyle.current
    private var style: PadComposerStyle { padStyle ?? storedStyle }

\g<1>",
        ),
        text(
            r"(            case [.]defaultStyle:\n)                defaultLayout\n",
            r"\g<1>                switch style {
                case .standard: connectedLayout
                case .expanded: expandedLayout
                case .compact, .floating: defaultLayout
                }
",
        ),
        text(
            "(    private var legacyLayout: some View [{])",
            r"    // The buttons sit inside the box, so each one's corner is the box's radius less the padding around it:
    // curves that share a centre, instead of a button that looks too round or too square for its corner.
    private var connectedLayout: some View {
        let padding = InterfaceScale.metric(4)
        let outer = ChatChromeMetrics.composerCornerRadius + padding
        let button = RoundedRectangle(cornerRadius: outer - padding, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .bottom, spacing: InterfaceScale.metric(6)) {
                leading.background(.primary.opacity(0.08), in: button)
                input
                accessories
                send.background(.primary.opacity(0.08), in: button)
            }
            .padding(padding)
        }
        .frame(maxWidth: .infinity)
        .background { ComposerFocusSurface(focus: focus) }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: outer, style: .continuous))
        .composerOverlay(overlay)
    }

    private var expandedLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            input
                .frame(minHeight: InterfaceScale.metric(48), alignment: .top)
                .padding(.horizontal, InterfaceScale.metric(14))
                .padding(.top, InterfaceScale.metric(4))
            HStack(alignment: .bottom, spacing: InterfaceScale.metric(6)) {
                leading.background(.primary.opacity(0.08), in: Circle())
                Spacer(minLength: 0)
                accessories
                send.background(.primary.opacity(0.08), in: Circle())
            }
            .padding(InterfaceScale.metric(6))
        }
        .frame(maxWidth: .infinity)
        .background { ComposerFocusSurface(focus: focus) }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: InterfaceScale.metric(26), style: .continuous))
        .composerOverlay(overlay)
    }

\g<1>",
        ),
        // Glass left blurry by a closed picker is dropped for a moment and built anew (PadGlassRefresh).
        text(
            r"([.]glassEffect\(\s*)[.]regular",
            r"\g<1>glass",
        ),
        text(
            r"(    var body: some View [{]\n)",
            r"    @Environment(\.isRebuildingGlass) private var isRebuildingGlass
    private var glass: Glass { isRebuildingGlass ? .identity : .regular }

\g<1>",
        ),
    ]),
    ("ChatChromeMetrics.swift", &[
        text(
            r"(composerControlHeight: CGFloat [{] InterfaceScale[.]metric\()36\)",
            r"\g<1>PadComposerStyle.current == .compact ? 32 : 36)",
        ),
    ]),
    // The input bar rebuilds its buttons when the layout changes their size.
    ("ComposerView.swift", &[
        text(
            r"(struct ComposerView: View [{]\n)",
            r"\g<1>    @AppStorage(PadComposerStyle.storageKey) private var padStyle = PadComposerStyle.current
",
        ),
    ]),
    // The layout choice only applies to the default input bar.
    ("InputBarSettingsSection.swift", &[
        text(
            r"(            [.]settingsControlAnchor\([.]composerBarAppearance, state: state\)\n)",
            r"\g<1>            if value.composerBarAppearance == .defaultStyle { PadComposerStylePicker() }
",
        ),
    ]),
    // With no Form to see through, the empty Changelog and Acknowledgements pages showed the sheet's plain white.
    ("AboutDocumentPages.swift", &[
        // Release notes and licenses are pushed pages with no form to carry the theme.
        text(
            r"([.]frame\(maxWidth: InterfaceScale[.]metric\(784\)\)\n +[.]frame\(maxWidth: [.]infinity\)\n        [}]\n)",
            r"\g<1>        .padThemedPage()
",
        ),
        text(
            r#"(\n        [.]navigationTitle\("(?:Changelog|Third-Party Acknowledgements)"\))"#,
            r"\g<1>
        .containerBackground(for: .navigation) { SakuraCordThemeBackground() }",
        ),
        // The shim's own height fitting runs the same TextKit 1 layout and throws at launch; sizeThatFits below already sizes this view.
        text(
            r"(        textView[.]isVerticallyResizable = )true\n",
            r"\g<1>false
",
        ),
        // UITextView's TextKit 1 layout throws when SwiftUI sizes the release notes, so measure the text itself.
        text(
            r"(?s)        guard let layoutManager = textView[.]layoutManager,\n.*?layoutManager[.]usedRect[(]for: textContainer[)][.]height[)]\n        [)]\n",
            r"        let width = proposal.width ?? 720
        guard width.isFinite, width > 0 else { return nil }
        let height = textView.textStorage.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        ).height
        return CGSize(width: width, height: ceil(height))
",
        ),
    ]),
    // The split view's own background is opaque white; the themed gradient has to be its background.
    ("SakuraCordSessionLoadingView.swift", &[
        // A phone has no room for macOS's three columns, so switching accounts shows only the list, over the theme.
        text(
            r"(?s)(    private var embeddedChrome: some View [{]\n).*?\n(    [}]\n\n    private var serverRail)",
            r"\g<1>        HStack(spacing: 0) {
            serverRail
            channelSidebar
        }
        .background { SakuraCordThemeBackground().ignoresSafeArea() }
\g<2>",
        ),
        text(
            r"(        [}]\n)(        [.]toolbar [{]\n            if !isAccountSwitch)",
            r"\g<1>        .containerBackground(for: .navigationSplitView) { SakuraCordThemeBackground() }
\g<2>",
        ),
        text(
            r"(                max: ChatChromeMetrics[.]serverRailWidth \+ 310\n            \)\n)",
            r"\g<1>            .containerBackground(for: .navigation) { SakuraCordThemeBackground() }
",
        ),
        text(
            r#"(            workspace\n)(                [.]navigationTitle\(\"\"\))"#,
            r"\g<1>                .containerBackground(for: .navigation) { SakuraCordThemeBackground() }
\g<2>",
        ),
    ]),
    // The page is laid out for a 1180 pt window: a main column beside a 360 pt details column, and a header of
    // large title and labelled buttons. On a phone the columns stack and the header shrinks to fit.
    // A cover that has not loaded left a hole in the grid.
    ("ProfileGameWidgetCard.swift", &[
        text(
            r"(        ProfileWidgetImageView\(url: game\?[.]coverURL, animates: animates, contentMode: [.]fill\)\n)",
            r#"\g<1>            .background { Rectangle().fill(.quaternary).overlay { Image(systemName: "gamecontroller.fill").foregroundStyle(.tertiary) } }
"#,
        ),
    ]),
    ("ProfileGameView.swift", &[
        // News and similar games answer 404 for a game that has none, which is no failure of the page.
        text(
            r"(        DiscordAPIDiagnosticStore[.]shared[.]recordClientFailure[(]error[)]\n)",
            r#"        if section != "details", case .transport(status: 404, requestID: _)? = error as? ChatProviderError { return }
\g<1>"#,
        ),
        // On a phone the action buttons share the header row with the cover and left the title about 64 pt; they sit
        // in the top corner instead, above the title, which keeps the width beside the cover.
        text(
            r"(?s)            Spacer\(minLength: InterfaceScale[.]metric\(8\)\)\n(            if !navigation[.]isEmpty [{].*?                [.]disabled\(editor[.]isSaving\)\n)        [}]\n        [.]frame\(height: InterfaceScale[.]metric\(114\)\)\n    [}]\n",
            r"            if UIDevice.current.userInterfaceIdiom != .phone {
                Spacer(minLength: InterfaceScale.metric(8))
                headerControls
            }
        }
        .frame(height: InterfaceScale.metric(114))
        .overlay(alignment: .topTrailing) { if UIDevice.current.userInterfaceIdiom == .phone { headerControls } }
    }

    private var headerControls: some View {
        HStack(alignment: .top, spacing: InterfaceScale.metric(16)) {
\g<1>        }
    }
",
        ),
        text(
            r"Spacer\(minLength: InterfaceScale[.]metric\(24\)\)\n( +Text\(game[.]name\))",
            r"Spacer(minLength: 30)
\g<1>",
        ),
        text(
            r"HStack\(alignment: [.]top, spacing: InterfaceScale[.]metric\(24\)\) [{]\n",
            r"(UIDevice.current.userInterfaceIdiom == .phone ? AnyLayout(VStackLayout(alignment: .leading, spacing: InterfaceScale.metric(24))) : AnyLayout(HStackLayout(alignment: .top, spacing: InterfaceScale.metric(24)))) {
",
        ),
        text(
            r"ProfileGameDetails\(metadata: metadata, open: openLink\)[.]frame\(width: InterfaceScale[.]metric\(360\)\)",
            "ProfileGameDetails(metadata: metadata, open: openLink).frame(width: nil).frame(maxWidth: .infinity)",
        ),
        text(
            r"Text\(game[.]name\)[.]font\([.]interfaceSystem\(size: 32, weight: [.]bold\)\)",
            "Text(game.name).font(.interfaceSystem(size: 22, weight: .bold)).lineLimit(2)",
        ),
        text(
            r#"[}] label: [{] Label\(\"Add to Profile\", systemImage: \"plus\"\) [}]"#,
            r#"} label: { if UIDevice.current.userInterfaceIdiom == .phone { Image(systemName: "plus").accessibilityLabel("Add to Profile") } else { Label("Add to Profile", systemImage: "plus") } }"#,
        ),
    ]),
    // No hover on a phone, so the button's resting tint is its only box; 0.06 vanishes on the pastel popover.
    ("ProfileWidgetCollectionButton.swift", &[
        text("backgroundOpacity: 0[.]06", "backgroundOpacity: 0.16"),
        // The profile is a sheet UIKit presents, which a window modal sits behind; the board rises from the bottom like it.
        text(r"[.]windowModal\((isPresented: [$]showsBoard|item: [$]selectedGame)\)", r".padProfileSheet(\g<1>)"),
        // The sheet takes its height from its content; the Mac's fixed 640 left a phone's card mostly empty.
        text(
            r"[.]windowModalSize\(width: InterfaceScale[.]metric\(420\), height: InterfaceScale[.]metric\(640\)\)",
            ".windowModalSize(width: InterfaceScale.metric(420), height: nil)",
        ),
    ]),
    // Grouped form cells are opaque white, hiding the theme the Settings list lets through.
    ("SettingsPageComponents.swift", &[
        text(r"(        Form [{]\n            content)(\n)", r"\g<1>.padSettingsRow()\g<2>"),
        // A page's own navigation stack paints an opaque system background over the sheet's theme.
        text(r"[.]scrollContentBackground\([.]hidden\)", ".padThemedPage()"),
    ]),
    // A bare form skips the themed rows and background every other settings page gets.
    ("SensitiveContentSettingsPage.swift", &[
        text(r"\bForm [{]\n", "SettingsForm {\n"),
    ]),
    // Opaque system cards sit on the theme like the Settings rows do.
    ("GuildGuideView.swift", &[
        text(r"[.]background\([.]background, in:", ".background(.ultraThinMaterial, in:"),
        text(r"AnyShapeStyle\([.]background\)", "AnyShapeStyle(.ultraThinMaterial)"),
    ]),
    // A phone's Messages tile opens the conversation list; reopening the last DM would skip it.
    // A phone's side chat covers the whole screen, so opening a voice channel's chat by default hid its call
    // stage and Join button; the chat stays one tap away in the toolbar.
    ("AppModelSideConversations.swift", &[
        text(
            "if selectedChannel[?][.]kind == [.]voice, let selectedChannelID [{]",
            "if selectedChannel?.kind == .voice, UIDevice.current.userInterfaceIdiom != .phone, let selectedChannelID {",
        ),
    ]),
    // A phone shows one column at a time, so a restored conversation has to be brought in front of the list.
    ("AppModelBootstrap.swift", &[
        text(
            r"(\n            selectedChannelID = retainedChannel[.]id\n        [}]\n)",
            r"\g<1>        if let restoredLaunchChannel, selectedChannelID == restoredLaunchChannel.id {
            PadLayout.forModel(self).opensRestoredConversation = true
        }
",
        ),
    ]),
    ("AppModelNavigation.swift", &[
        // A server opened for the first time starts in its main chat, "general". Otherwise, as its uncategorized top
        // channel is often a hub or guide, a channel inside a category comes first.
        text(
            r"        return textChannels[.]first[?][.]id [?][?] channels[.]first[?][.]id\n",
            r#"        let general = textChannels.first { $0.kind == .text && $0.name.lowercased() == "general" }
        return (general ?? textChannels.first { $0.categoryID != nil })?.id ?? textChannels.first?.id ?? channels.first?.id
"#,
        ),
        text(
            r"let keepsFriends = guildID == nil && [(]rememberedDirectMessage == [.]friends \|\| friends[.]isPresented[)]",
            "let keepsFriends = guildID == nil && true",
        ),
        // With the back-button style a server tile opens that server's channel list rather than a channel;
        // the drawer restores the server's last channel beneath its list.
        text(
            "(        if !keepsFriends), restoredChannelID != nil",
            r"        if PadNavigationStyle.opensServersOnList, guildID != nil { selectedChannelID = nil }
\g<1>, !PadNavigationStyle.opensServersOnList || guildID == nil, restoredChannelID != nil",
        ),
        text(
            r"(\n            selectedChannelID = preferredChannelID\n)",
            r"
            PadLayout.forModel(self).restoredChannelID = preferredChannelID\g<1>",
        ),
    ]),
    // The phone port drops the window opacity slider; the blur backdrop it needs is a macOS window feature.
    ("AppearanceSettingsPage.swift", &[
        text(r"\n    @Environment\(\\[.]accessibilityReduceTransparency\) private var reduceTransparency", ""),
        text(r"(?s)\n    private var windowOpacityHelp: String [{].*?\n    [}]\n", ""),
        text(
            r#"(?s)                LabeledContent\("Window Opacity"\) [{].*?[.]settingsControlAnchor\([.]windowOpacity, state: state\)\n\n"#,
            "",
        ),
        text("theme, appearance, and window opacity to", "theme and appearance to"),
        // A plain accent picker sits above the theme editor, which no longer owns the accent.
        text(
            r"(                GradientThemeEditor[(]\n)",
            r"                PadAccentColorRow()

\g<1>",
        ),
        text(
            r"(\n        [}]\n        [.]settingsResetConfirmation\()",
            r#"
            Section {
                PadTypingStyleRow()
            } header: {
                Text("Chat")
            }\g<1>"#,
        ),
        text(
            r"(\n        [}]\n        [.]settingsResetConfirmation\()",
            r"
            PadAppIconSection()\g<1>",
        ),
        text(
            r##"( +SettingsPageForm\(page: [.]appearance, state: state\) [{]\n)"##,
            r##"\g<1>            PadAppearanceSections()
"##,
        ),
    ]),
    // The floating dropdown positions itself from scroll and window-resize notifications that never
    // fire on a phone, so it lands wherever the keyboard moved the field. A popover tracks its anchor.
    ("SelectionField.swift", &[
        // The system popover on a phone is already glass; a backing and a second layer of glass inside it read as an opaque card.
        text(
            r"[.]background[(]Color[(]nsColor: [.]windowBackgroundColor[)][.]opacity[(]0[.]78[)], in: ([^\n]*)\)\n( +)[.]glassEffect[(][.]regular, in: ",
            r".background(Color.clear, in: \g<1>)
\g<2>.glassEffect(.identity, in: ",
        ),
        text(
            r"(?s)[.]background [{]\n\s+SelectionFieldDropdown[(].*?\n        [}]\n",
            r".popover(isPresented: Binding(get: { isExpanded }, set: { if !$0 { close(.dismissed) } })) {
            menu(height: resultHeight)
                .disabled(!isEnabled)
                .frame(width: min(UIScreen.appBounds.width - 48, 340), height: resultHeight)
                .presentationCompactAdaptation(.popover)
        }
",
        ),
    ]),
    // Photos lead the attach menu, as the most common thing to send from a phone.
    ("GIFPickerView.swift", &[
        // On a phone the picker fills its bottom sheet instead of sitting in a fixed-size popover.
        text(
            r"[.]frame\(width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric\(420\)\)",
            ".frame(maxWidth: .infinity, maxHeight: .infinity)",
        ),
        // A phone's keyboard waits for a tap on the search field rather than covering the GIFs on open.
        with(r"(await Task[.]yield[(][)]\n *)isFocused = true", |m| m[1].trim_end().to_owned()),
        // The hairline vanishes against the glass behind it.
        text(
            r"\n( +)Divider\(\)\n\n( +if page == [.]landing)",
            r"
\g<1>Divider().overlay(Color.primary.opacity(0.22))

\g<2>",
        ),
    ]),
    ("ComposerSlowmodeIndicator.swift", &[
        // A phone's send slot sits inside the input pill, so the countdown aligns with the pill's own edge.
        text(
            r"(        case [.]defaultStyle:\n)",
            r"\g<1>            UIDevice.current.userInterfaceIdiom == .phone ? ChatChromeMetrics.composerCornerRadius / 2 :
",
        ),
    ]),
    ("ComposerView.swift", &[
        // A phone can attach a photo it takes.
        text(
            r"(    @State private var showPhotosPicker = false\n)",
            r"\g<1>    @State private var showCamera = false
",
        ),
        text(
            r"(?s)(        [.]modifier\(ComposerPhotosPicker\(\n.*?\n        \)\)\n)",
            r"\g<1>        .modifier(PadCameraCapture(model: model, destination: conversation, isPresented: $showCamera))
        .modifier(PadGlassRefresh(isPickerOpen: showPhotosPicker || showFileImporter || showCamera || showEmojiPicker || showGIFPicker || showStickerPicker))
",
        ),
        // A phone's + button is a native menu, which UIKit grows out of the button; the popover stays for the other states.
        text(
            r"( +)composerLeadingButton[(]appearance: appearance[)]\n( +[.]escapeDismissiblePopover)",
            r"\g<1>padComposerLeading(appearance: appearance)
\g<2>",
        ),
        text(
            "(    private var composerGIFPicker: some View [{])",
            r#"    /// A phone's + button is a native menu, which UIKit grows out of the button itself.
    @ViewBuilder private func padComposerLeading(appearance: ComposerBarAppearance) -> some View {
        if case .idle = voiceMessage.phase, hasComposerActions, !hasActiveCommand, voiceMessage.canPreview {
            Menu {
                if canAddAttachments {
                    Button("Select from Photos", systemImage: "photo.on.rectangle") { showPhotosPicker = true }
                    if PadCameraCapture.isAvailable { Button("Take Photo", systemImage: "camera") { showCamera = true } }
                    Button("Upload a File", systemImage: "doc.badge.plus") { showFileImporter = true }
                }
                if canCreateThread {
                    Button { model.beginThreadCreation() } label: {
                        Label { Text("Create Thread") } icon: { SakuraCordSystemSymbol.swiftUIImage(named: SakuraCordSystemSymbol.thread) }
                    }
                }
                if canCreatePoll { Button("Create a Poll", systemImage: "chart.bar.xaxis") { showPollCreator = true } }
                if !isCreatingThread, activeConversationID != nil {
                    Button("Schedule Message", systemImage: "clock") { showScheduler = true }
                }
                ComposerTranslateDraftRow(model: model, destination: conversation) {}
            } label: {
                ComposerActionButton(
                    icon: Image(systemName: leadingSymbol), help: leadingHelp, iconSize: 19, iconWeight: .regular,
                    showsHoverBackground: appearance == .legacy, appearance: appearance, action: nil
                )
                // Without a preview shape the menu lifts the whole bar glass, which then vanishes behind it.
                .contentShape(.contextMenuPreview, Circle())
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
        } else {
            composerLeadingButton(appearance: appearance)
        }
    }

\g<1>"#,
        ),
        // A phone's one emoji button opens a panel with GIF and sticker tabs, so those two buttons go.
        text(
            r"(    @State private var showEmojiPicker = false\n)",
            r"\g<1>    @State private var padMediaTab = PadMediaTab.emoji
",
        ),
        text(
            r"if model[.]supportedCapabilities[.]contains\([.]gifs\), !isCreatingThread [{]\n( *)ComposerIconView\(icon: [.]gif",
            r"if model.supportedCapabilities.contains(.gifs), !isCreatingThread, UIDevice.current.userInterfaceIdiom != .phone {
\g<1>ComposerIconView(icon: .gif",
        ),
        text(
            r"if model[.]supportedCapabilities[.]contains\([.]stickers\), !isCreatingThread [{]\n( *)ComposerIconView\(icon: [.]sticker",
            r"if model.supportedCapabilities.contains(.stickers), !isCreatingThread, UIDevice.current.userInterfaceIdiom != .phone {
\g<1>ComposerIconView(icon: .sticker",
        ),
        text(
            r"( *)composerEmojiPicker\n( *)[}]\n( *)[.]frame\(width: accessoryButtonSize",
            r"\g<1>composerMediaPicker
\g<2>}
\g<3>.frame(width: accessoryButtonSize",
        ),
        text(
            "(    private var composerGIFPicker: some View [{])",
            r"    @ViewBuilder private var composerMediaPicker: some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            PadMediaPickerTabs(tab: $padMediaTab, hasGIFs: model.supportedCapabilities.contains(.gifs) && !isCreatingThread, hasStickers: model.supportedCapabilities.contains(.stickers) && !isCreatingThread) {
                composerEmojiPicker
            } gifs: {
                composerGIFPicker
            } stickers: {
                composerStickerPicker
            }
        } else {
            composerEmojiPicker
        }
    }

\g<1>",
        ),
        text(
            r"( *)showGIFPicker = false\n( *Task [{] @MainActor in)",
            r"\g<1>showGIFPicker = false
\g<1>showEmojiPicker = false
\g<2>",
        ),
        text(
            r"( *)showStickerPicker = false\n( *Task [{] @MainActor in)",
            r"\g<1>showStickerPicker = false
\g<1>showEmojiPicker = false
\g<2>",
        ),
        text(
            r"(?s)(                                    Button [{]\n                                        showComposerActions = false\n                                        showFileImporter = true\n.*?\n                                    [}]\n)(                                    Button [{]\n                                        showComposerActions = false\n                                        showPhotosPicker = true\n.*?\n                                    [}]\n)",
            r"\g<2>\g<1>",
        ),
        // The GIF picker is a sheet on a phone; the keyboard behind it has nothing to type into until its search is tapped.
        text(
            r"([.]onChange\(of: showGIFPicker\) [{] wasPresented, isPresented in\n)",
            r"\g<1>            if isPresented, UIDevice.current.userInterfaceIdiom == .phone {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
",
        ),
        // The phone's one media panel sits where the keyboard rises, so the keyboard goes while it is open.
        text(
            r"([.]onChange\(of: showEmojiPicker\) [{] wasPresented, isPresented in\n)",
            r"\g<1>            if isPresented, UIDevice.current.userInterfaceIdiom == .phone {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
",
        ),
        // A phone's media panel is a bottom sheet, which keeps its search field above the keyboard on its own.
        text(
            r"( *)StableReactionPickerPresenter\(\n( *)isPresented: [$]showEmojiPicker,",
            r"\g<1>StableReactionPickerPresenter(
\g<2>isPresented: UIDevice.current.userInterfaceIdiom == .phone ? .constant(false) : $showEmojiPicker,",
        ),
        text(
            r"( *)(composerMediaPicker\n)( *)[}]\n( *)[.]frame\(width: accessoryButtonSize, height: accessoryButtonSize\)\n",
            r"\g<0>\g<4>.sheet(isPresented: UIDevice.current.userInterfaceIdiom == .phone ? $showEmojiPicker : .constant(false)) {
\g<4>    composerMediaPicker
\g<4>        .presentationDetents([.medium, .belowBar])
\g<4>        .presentationDragIndicator(.visible)
\g<4>        .padGlassSheet()
\g<4>}
",
        ),
    ]),
    ("NativeTimelineCanvasInteractions.swift", &[
        text(
            r"(                saveToDefaultFolder: [{] \[weak self\] in\n                    self[?][.]saveMedia\(item, to: [.]defaultFolder\)\n                [}])\n",
            r"\g<1>,
                saveToPhotos: item.canSaveToPhotos ? { [weak self] in self?.saveMedia(item, to: .photos) } : nil
",
        ),
        // A phone's picker is a bottom sheet; closing the picker closes the sheet too.
        text(r"(\n( +))(self[.]reactionPickerCoordinator[.]close\()", r"\g<1>PadReactionSheet.dismiss()\g<1>\g<3>"),
        text(
            r"(\n        )(reactionPickerCoordinator[.]update\(\n            sourceView: reactionPickerSource,)",
            r"\g<1>if PadReactionSheet.present(content, from: self) { return }\g<1>\g<2>",
        ),
        // A phone opens a video in the viewer, as it does an image, instead of playing it in the timeline.
        text(
            "if region[.]isVideo, !region[.]isSpoiler",
            "if region.isVideo, UIDevice.current.userInterfaceIdiom != .phone, !region.isSpoiler",
        ),
        // The long-press menu leads with the quick-reaction row the macOS hover bar shows.
        text(
            r"(\n( +)let canDelete = model[?][.]canDeleteMessage\(row[.]message\) == true\n +let menu = NSMenu\(\)\n +menu[.]autoenablesItems = false\n)",
            r"\g<1>\g<2>if let quickReactions = quickReactionMenuItem(for: row.message, react: actions.react) {
\g<2>    menu.addItem(quickReactions)
\g<2>    menu.addItem(.separator())
\g<2>}
",
        ),
        text(
            r"guard let hit,\n(\s+)let reaction = hit.reaction,",
            r"guard isFrontmostAtPointer,
\g<1>let hit,
\g<1>let reaction = hit.reaction,",
        ),
    ]),
    // arrowEdge means the anchor's edge on macOS but the popover's edge on iOS, where
    // it is also strict: a popover forced toward a window edge collapses. Without it,
    // iPadOS picks a side that fits, as macOS does when the requested side has no room.
    ("ServerTagCard.swift", &[
        text(r"[.]popover\(isPresented: [$]isPresented, arrowEdge: [.]bottom\)", ".popover(isPresented: $isPresented)"),
    ]),
    ("NativeMemberListViewBridge.swift", &[
        text(
            r"(final class NativeMemberListScrollView: NSScrollView [{]\n)",
            r"\g<1>    override var ak_insetsBelowToolbar: Bool { true }

",
        ),
        text(r"width: max\(0, contentSize[.]width\)", "width: max(0, nsContentSize.width)"),
    ]),
    // The pickers open over the button that triggered them, and a glass arrow says which.
    // A phone's reaction picker is a bottom sheet like the composer's, not a screen-sized popover pointing at a tiny button.
    ("MessageInteractionOverlays.swift", &[
        text(
            r"(?s)(            StableReactionPickerPresenter\(\n                isPresented: )([$]isPickerPresented)(,\n.*?\) [{]\n)(                EmojiPickerView\(.*?\n                \)\n)(            [}]\n            [.]frame\(\n                width: width,\n                height: height\n            \)\n        [}]\n)",
            r"\g<1>padPopoverBinding(\g<2>)\g<3>\g<4>\g<5>        .sheet(isPresented: padSheetBinding($isPickerPresented)) {
\g<4>                    .padding(.top, 16)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .padGlassSheet()
        }
",
        ),
        // A phone has no Esc or Return key to hint at, so Cancel and Save show their titles alone.
        text(
            r"(?s)( +)(Text\(key\)\n.*?[.]accessibilityHidden\(true\)\n)",
            r"\g<1>if UIDevice.current.userInterfaceIdiom != .phone {
\g<1>\g<2>\g<1>}
",
        ),
    ]),
    ("StableReactionPickerPopover.swift", &[
        text(
            r"(            popover[.]behavior = behavior\n)",
            r"\g<1>            popover.showsArrow = true
",
        ),
    ]),
    ("StableAnchoredPopover.swift", &[
        text(r"!self[.]isInsidePopover\(event[.]window, popover: popover\)", "!popover.ak_contains(event)"),
        text(
            r"popover[.]contentViewController[?][.]view[.]window[?][.]ignoresMouseEvents =\s*configuration[.]ignoresMouseEvents",
            "popover.contentViewController?.view.isUserInteractionEnabled = !configuration.ignoresMouseEvents",
        ),
    ]),
    ("PopoverEscapeKeyCoordinator.swift", &[
        text(
            r"arrowEdge: arrowEdge\n",
            r"arrowEdge: nil
",
        ),
        text(
            r"(?m)^( +)(content\((?:value)?\))\n( +)[.]background [{]",
            r"\g<1>\g<2>
\g<3>.fixedSize()
\g<3>.presentationCompactAdaptation(.popover)
\g<3>.presentationSizing(.fitted)
\g<3>.background {",
        ),
    ]),
    ("NativeMemberListCanvasView.swift", &[
        text(r"override func draw\(_ dirtyRect: NSRect\) [{]", "func drawCanvas(_ dirtyRect: NSRect) {"),
        text(
            r"(    var avatarOverlays: \[ItemID: NSHostingView<AnyView>\] = \[:\]\n)",
            r"\g<1>    var padRowAccessories: [ItemID: (member: Member, host: NSHostingView<AnyView>)] = [:]
",
        ),
        text(
            r"(    override func updateTrackingAreas\(\) [{])",
            r"    private lazy var viewportBacking: NSViewportBackingView = {
        let backing = NSViewportBackingView(frame: .zero)
        backing.drawContent = { [weak self] rect in self?.drawCanvas(rect) }
        backing.drawsAsynchronously = { MetalFeature.timeline.isEnabled }
        return backing
    }()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        viewportBacking.attach(to: self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        viewportBacking.reposition()
    }

    override func setNeedsDisplay() { viewportBacking.invalidate(nil) }
    override func setNeedsDisplay(_ rect: CGRect) { viewportBacking.invalidate(rect) }

\g<1>",
        ),
    ]),
    // A phone keeps every visible row's controls up (PadMemberRowAccessories), so the hovered row adds none.
    ("NativeMemberListOverlays.swift", &[
        text(
            r"(            installAvatarOverlays\(in: visible\)\n)",
            r"\g<1>            installPadRowAccessories(in: visible)
",
        ),
        text(
            r"        if let accessory = rowAccessory[?]\(member\) [{]",
            "        if UIDevice.current.userInterfaceIdiom != .phone, let accessory = rowAccessory?(member) {",
        ),
        // Hosted avatars and emoji must scroll with their painted rows, past the top safe area too.
        text(
            r"(?m)^( *)value[.]sizingOptions = \[\]$",
            r"\g<0>
\g<1>value.safeAreaRegions = []",
        ),
    ]),
    ("DiscordCaptchaPresentation.swift", &[
        // A fixed 520-point panel is wider than a phone, and widens the sign-in screen behind it even while hidden.
        // On a phone the panel holds just the checkbox until the picture challenge opens and needs a phone-sized 430 points.
        text(
            r"[.]frame\(width: InterfaceScale[.]metric\(520\), height: InterfaceScale[.]metric\(590\)\)",
            r#".frame(maxWidth: InterfaceScale.metric(520)).frame(height: InterfaceScale.metric(challengeOpened ? 430 : 110))
                .animation(.spring(duration: 0.35), value: challengeOpened)
                .onReceive(NotificationCenter.default.publisher(for: .init("SakuraCordCaptchaOpened")).receive(on: RunLoop.main)) { _ in challengeOpened = true }"#,
        ),
        text(
            r"(    let interactionRequired: \(\) -> Void\n    let onToken: \(String[?]\) -> Void\n)",
            r"\g<1>    @State private var challengeOpened = false
",
        ),
        text(
            r"( *)guard event == [.]open else [{] return [}]\n",
            r#"\g<0>\g<1>NotificationCenter.default.post(name: .init("SakuraCordCaptchaOpened"), object: nil)
"#,
        ),
        text(
            r#"webView[.]setValue\(false, forKey: "drawsBackground"\)"#,
            "webView.isOpaque = false; webView.backgroundColor = .clear; webView.scrollView.backgroundColor = .clear",
        ),
    ]),
    // iPadOS draws its sidebar toggle where macOS draws the server name; keep the
    // toggle at the sidebar's trailing edge, which is where macOS places it.
    // macOS sets this through a private NSApplication accent.
    ("AppAccentColorController.swift", &[
        text(
            r"(?s)    func start\(\) [{].*?\n    [}]\n.*?    func apply\(\) [{].*?\n    [}]\n",
            r"    func start() {
        hasStarted = true
        apply()
    }

    /// The tint every view inherits, on each theme commit.
    func apply() {
        guard hasStarted else { return }
        let accent = SakuraCordThemeStore.shared.accentNSColor()
        NSColor.ak_accentColor = accent
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.tintColor = accent }
        }
    }
",
        ),
    ]),
    ("MyAccountSettingsPage.swift", &[
        // A phone's account page ends its identity with sign-out and a full reset.
        text(
            r"(                if let details = accountState[.]details [{]\n                    AccountInformationSection)",
            r"                PadAccountDangerSection(model: model)

\g<1>",
        ),
    ]),
    ("SettingsView.swift", &[
        // A bug report names the Settings page it was made from.
        text(
            r"    var body: some View [{]\n(        switch state[.]selectedPage [{]\n)",
            r"    var body: some View {
        page.onChange(of: state.selectedPage, initial: true) { _, page in PadBugReporter.settingsPage = page.rawValue }
    }

    @ViewBuilder private var page: some View {
\g<1>",
        ),
        // A column's background belongs to its content here; set outside the split view it does nothing.
        text(
            r"[.]navigationSplitViewColumnWidth\(min: 190, ideal: 220, max: 280\)",
            r".containerBackground(.clear, for: .navigation)
            \g<0>",
        ),
        text(
            r"(profileEditor: profileEditor\n            \))(\n        [}]\n        [.]searchable)",
            r"\g<1>
            .containerBackground(.clear, for: .navigation)\g<2>",
        ),
        // Searching hides the navigation bar by default, which pulled the results up under the sheet's top edge.
        text(
            r"([.]searchFocused\([$]isSearchFocused\)\n)",
            r"\g<1>        .searchPresentationToolbarBehavior(.avoidHidingContent)
",
        ),
        // The compact stack is told outright to show the page a result chose, since it can lose the push to the search that is closing.
        text(
            "onSearchResultActivated: dismissSearchFocus",
            "onSearchResultActivated: { compactColumn = .detail; dismissSearchFocus() }",
        ),
        // A page asked for from outside Settings, such as by an update notification, would otherwise stay behind the list of pages.
        text(
            r"(            guard let request = navigationRouter[.]request else [{] return [}]\n)",
            r"\g<1>            compactColumn = .detail
",
        ),
        // A phone shows one column at a time, and starts on the list of pages rather than the first page.
        text(
            r"(    @State private var columnVisibility: NavigationSplitViewVisibility = [.]all\n)",
            r"\g<1>    @State private var compactColumn: NavigationSplitViewColumn = .sidebar
",
        ),
        text(
            r"NavigationSplitView\(columnVisibility: [$]columnVisibility\) [{]",
            "NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $compactColumn) {",
        ),
        text(r"minWidth: InterfaceScale[.]windowLength\(1060, axis: [.]horizontal\)", "minWidth: 0"),
        // macOS sizes its window to this; a sheet has its own width, and the rest was left empty.
        text(r"maxWidth: InterfaceScale[.]windowLength\(1060, axis: [.]horizontal\)", "maxWidth: .infinity"),
        text(
            r"(\n        case [.]about:\n            AboutSettingsPage\()",
            r"
        case .liveActivities:
            LiveActivitiesSettingsView(model: model, state: state)
        case .appIntents:
            AppIntentsSettingsView(model: model, state: state)
        case .experimental:
            ExperimentalSettingsView(state: state)\g<1>",
        ),
    ]),
    // Live Activities and App Intents are the phone's own, so their pages and links exist only here.
    ("SettingsDeepLinkDestination.swift", &[
        text(
            r#"(\n        case [.]about: "about")"#,
            r#"
        case .liveActivities: "live-activities"
        case .appIntents: "app-intents"
        case .experimental: "experimental"\g<1>"#,
        ),
    ]),
    // A compact window shows one column at a time; the overflow button can hold everything.
    ("WorkspaceToolbarItems.swift", &[
        // Tabs shows the inbox as its own page under the drawer, so the chat's button must not float a second one over it.
        text(
            "isPresented: isEnabled && model[.]inbox[.]isPresented,",
            "isPresented: isEnabled && model.inbox.isPresented && !(PadNavigationLayout.isTabs && PadLayout.forModel(model).drawerIsOpen),",
        ),
        // Touch targets, as Apple recommends for a finger.
        text(r"[.]frame\(minHeight: 36\)", ".frame(minHeight: 44)"),
        text(r"[.]frame\(minWidth: 36\)", ".frame(minWidth: 44)"),
        text("static let iconSize: CGFloat = 17", "static let iconSize: CGFloat = 21"),
        // A phone shows threads as a sheet; the anchored panel squeezes under the toolbar there.
        text(
            "isPresented: isEnabled && model[.]threadBrowser[.]isPresented,",
            "isPresented: isEnabled && model.threadBrowser.isPresented && UIDevice.current.userInterfaceIdiom != .phone,",
        ),
        text(
            r"(        [)] [{] ThreadBrowserPopoverView\(model: model\) [}]\n            [.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity\)\n)(    [}]\n[}])",
            r"\g<1>            .sheet(isPresented: padSheetBinding(Binding(
                get: { isEnabled && model.threadBrowser.isPresented },
                set: { if !$0 { model.dismissThreadBrowser() } }
            ))) {
                ThreadBrowserPopoverView(model: model)
                    .padding(.top, 16)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
\g<2>",
        ),
        text(
            r"(    var presentsPanels = true\n)",
            r"\g<1>    @State private var openSubmenuID: String?
    var gathersEverything = false
    var privateChannel: Channel?
",
        ),
        // A phone's menu grows out of its button, as a system menu does, rather than appearing beside it.
        // The header redraws constantly in a call, and the native menu closed itself as it opened, so a call keeps the popup.
        text(
            r#"(        )Button [{]\n            presenter[.]show\(menu\)\n        [}] label: [{]\n            Label\(\"More\", systemImage: \"chevron[.]right[.]2\"\)\n        [}]\n"#,
            r#"\g<1>Group {
        if UIDevice.current.userInterfaceIdiom == .phone, model.activeVoiceChannel == nil {
            // A system menu morphs out of its button and back into it, which a popover cannot.
            Menu {
                // A phone's submenu opens over its parent, so the menu swaps to it in place and resizes.
                // Looked up by ID so a reopened menu shows the current chat's choices, not the ones it was opened with.
                if case .submenu(let children)? = menu.sections.joined().first(where: { $0.id == openSubmenuID })?.content {
                    Button("Back", systemImage: "chevron.backward") { openSubmenuID = nil }
                        .menuActionDismissBehavior(.disabled)
                    Section {
                        ForEach(children) { child in
                            if case .action(let run) = child.content {
                                Button {
                                    openSubmenuID = nil
                                    run()
                                } label: {
                                    if child.isChecked { Label(child.title, systemImage: "checkmark") } else { Text(child.title) }
                                }
                            }
                        }
                    }
                } else {
                ForEach(Array(menu.sections.enumerated()), id: \.offset) { _, section in
                Section {
                ForEach(section) { entry in
                    if case .action(let run) = entry.content {
                        // Threads' symbol is the app's own, which only its loader resolves; a menu
                        // tints only a bare template Image, so it takes no view modifiers here.
                        Button(action: run) {
                            Label { Text(entry.title) } icon: { entry.systemImage.map { $0 == SakuraCordSystemSymbol.thread ? SakuraCordSystemSymbol.bundledImage($0) : Image(systemName: $0) } }
                        }
                    } else if case .submenu = entry.content {
                        Button { openSubmenuID = entry.id } label: {
                            Label { Text(entry.title) } icon: { entry.systemImage.map { Image(systemName: $0) } }
                        }
                        .menuActionDismissBehavior(.disabled)
                    }
                }
                }
                }
                }
            } label: {
                Label("More", systemImage: "chevron.right.2")
            }
        } else {
            Button {
                presenter.show(menu)
            } label: {
                Label("More", systemImage: "chevron.right.2")
            }
        }
        }
"#,
        ),
        text(
            r"        return ThreadActionsMenu\(sections: \[entries\]",
            r"        if gathersEverything { entries += padGatheredEntries }
        return ThreadActionsMenu(sections: [entries]",
        ),
        text(
            r"(    private var menu: ThreadActionsMenu [{]\n)",
            r#"    private func padCall(_ channel: Channel, withVideo: Bool) {
        Task { [model] in
            if model.joinablePrivateCall(in: channel.id) != nil {
                await model.joinPrivateCall(in: channel, withVideo: withVideo)
            } else {
                await model.startPrivateCall(in: channel, withVideo: withVideo)
            }
        }
    }

    private var padGatheredEntries: [ThreadMenuEntry] {
        var entries: [ThreadMenuEntry] = []
        if let channel = privateChannel, model.activeVoiceChannel?.id != channel.id {
            // A phone keeps the voice call on the toolbar beside this menu.
            if UIDevice.current.userInterfaceIdiom != .phone {
                entries.append(ThreadMenuEntry(
                    id: "voice-call", title: "Start Voice Call", systemImage: "phone.fill",
                    content: .action { padCall(channel, withVideo: false) }
                ))
            }
            entries.append(ThreadMenuEntry(
                id: "video-call", title: "Start Video Call", systemImage: "video.fill",
                content: .action { padCall(channel, withVideo: true) }
            ))
        }
        // A DM's or group's title already shows its profile or member list.
        if privateChannel == nil {
            entries.append(ThreadMenuEntry(
                id: "members", title: "Members", systemImage: "person.2", content: .action(model.toggleMemberInspector)
            ))
        }
        return entries
    }

\g<1>"#,
        ),
    ]),
    ("RootView.swift", &[
        // One cover holds the legal notice and then setup, so nothing else can present in between.
        text(
            r"    @State private var needsLegalNotice = SakuraCordOnboardingStore[.]needsLegalAcknowledgement\n",
            r"    @State private var needsLegalNotice = SakuraCordOnboardingStore.needsLegalAcknowledgement
        || SakuraCordOnboardingStore.isSetupPending
    @State private var showsSetup = !SakuraCordOnboardingStore.needsLegalAcknowledgement
",
        ),
        // An overlay draws under the navigation bar, whose buttons then cover the legal notice. It is acknowledged
        // once the cover has gone, because What's New opens its own cover on that.
        text(
            r"[.]overlay [{]\n +if needsLegalNotice [{]\n(?:.*\n){4} +[.]transition\(.*\n +[}]\n +[}]\n",
            r".fullScreenCover(isPresented: $needsLegalNotice, onDismiss: SakuraCordOnboardingStore.acknowledgeLegalNotice) {
            if showsSetup {
                PadSetupView(model: model) {
                    SakuraCordOnboardingStore.isSetupPending = false
                    needsLegalNotice = false
                }
            } else {
                LegalNoticeView {
                    if SakuraCordOnboardingStore.isSetupPending {
                        withAnimation(.smooth) { showsSetup = true }
                    } else {
                        needsLegalNotice = false
                    }
                }
            }
        }
",
        ),
        // One chain this long is more than the type checker will solve in its time limit, and it gives up on
        // whichever closure it reaches first; the presentation modifiers form the second property.
        text(
            r"@ViewBuilder private var workspace: some View [{]\n",
            r"@ViewBuilder private var workspaceContent: some View {
",
        ),
        text(
            r"(        [}]\n)(        [.]modifier\(ExpandedProfilePresentationModifier\(model: model\)\)\n)",
            r"\g<1>    }

    @ViewBuilder private var workspace: some View {
        workspaceContent
\g<2>",
        ),
        // Typed closures keep this title-measuring chain inside the type checker's time limit on a loaded build machine.
        text(
            r"[.]onGeometryChange\(for: CGFloat[.]self\) [{] proxy in\n( +)proxy[.]size[.]width\n( +)[}] action: [{] width in\n",
            r".onGeometryChange(for: CGFloat.self) { (proxy: GeometryProxy) -> CGFloat in
\g<1>proxy.size.width
\g<2>} action: { (width: CGFloat) in
",
        ),
        // The toolbar sizes the title's pill from a separately measured copy; centring the name inside it keeps it
        // centred when that width is a little off, instead of leaving it hugging the leading edge.
        text(
            r"(            VStack\(alignment: )[.]leading(, spacing: 0\) \{\n                Text\(title\))",
            r"\g<1>.center\g<2>",
        ),
        // Only the main conversation title fills its pill; side-chat titles sharing the label stay leading-aligned.
        text(
            r"(            [.]padding\([.]horizontal, 8\)\n            [.]padding\([.]vertical, 5\)\n)",
            r"            .frame(maxWidth: .infinity)
\g<1>",
        ),
        text(
            r"(            [.]padding\([.]vertical, 5\)\n)(        [}]\n        [.]allowsHitTesting\(presentation[.]topic != nil\))",
            r"\g<1>            .contentShape(.rect)
\g<2>",
        ),
        // A phone's quick switcher drops in from the top like Spotlight, rather than appearing at once.
        text(
            "presentation == [.]quickSwitcher [?] [.]instantKeyboardOwned : [.]standard",
            "presentation == .quickSwitcher ? WindowModalBehavior(animates: true, capturesEscape: false, retainsHostWhenDismissed: true) : .standard",
        ),
        // Credential restoring shows the sign-in backdrop first, so it is dark like the sign-in that may follow.
        text(
            r"(                SakuraCordSignInBackdrop\(\)\n                    [.]ignoresSafeArea\(\)\n)",
            r"\g<1>                    .preferredColorScheme(.dark)
",
        ),
        // A phone's intro waits for Continue rather than handing over to sign-in by itself.
        text(
            r"(    private var showsInitialOnboarding: Bool [{]\n        )model[.]hasPendingLaunchWelcome\n",
            r"\g<1>model.hasPendingLaunchWelcome
",
        ),
        // A thread or forum post's title lists the people in it.
        text(
            r"(    var avatarIsMobile = false\n)(\}\n\nstruct ConversationToolbarLabel)",
            r"\g<1>    var thread: MessageThreadSummary?
\g<2>",
        ),
        text(
            r"return [.]init\(title: label[.]title, systemImage: SakuraCordSystemSymbol[.]thread\)",
            "return .init(title: label.title, systemImage: SakuraCordSystemSymbol.thread, thread: conversation.isThread ? model.openThread : nil)",
        ),
        // Tapping a group chat's title lists its members, as the topic does for a channel.
        text(
            r"            if presentation[.]topic != nil [{] isTopicPresented[.]toggle[(][)] [}]\n",
            r"            if presentation.topic != nil { isTopicPresented.toggle() } else if isGroup || presentation.thread != nil { topicPresentation.isMembers.toggle() } else if presentation.avatarChannel?.kind == .directMessage, let user = presentation.avatarChannel?.recipients.first { showProfile(user) }
",
        ),
        text(
            "[.]allowsHitTesting[(]presentation[.]topic != nil[)]",
            ".allowsHitTesting(presentation.topic != nil || presentation.avatarChannel != nil || presentation.thread != nil)",
        ),
        text(
            r"(    @State private var isTopicPresented = false\n)",
            r"\g<1>
    private var isGroup: Bool { presentation.avatarChannel?.kind == .groupDirectMessage }
",
        ),
        text(
            r"(        [.]onChange\(of: presentation[.]title\) [{] isTopicPresented = false [}]\n)",
            r#"\g<1>        .popover(isPresented: $topicPresentation.isMembers, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(presentation.thread.map { model?.threadMembersByID[$0.id] ?? [] } ?? model?.directMessageInspectorSections.flatMap(\.members) ?? []) { member in
                        MemberRow(member: member, isSelected: false) { showProfile(member.user) }
                            .contextMenu {
                                if let model, let channelID = presentation.avatarChannel?.id,
                                   model.canRemoveFromGroupDirectMessage(member.id, channelID: channelID) {
                                    Button("Remove From Group", systemImage: "person.badge.minus", role: .destructive) {
                                        // A failure alert can't present over the open member list.
                                        topicPresentation.isMembers = false
                                        model.removeFromGroupDirectMessage(member.user, channelID: channelID)
                                    }
                                }
                            }
                    }
                }
                .padding(8)
            }
            .frame(width: 300)
            .frame(maxHeight: 380)
            .task { if let thread = presentation.thread { try? await model?.loadThreadMembers(thread) } }
            .presentationCompactAdaptation(.popover)
        }
"#,
        ),
        text(
            r"(    private var isGroup: Bool [{][^\n]*[}]\n)",
            r"\g<1>
    private func showProfile(_ user: User) {
        let wasListing = topicPresentation.isMembers
        topicPresentation.isMembers = false
        Task {
            // The member list must finish closing before another presentation can start.
            if wasListing { try? await Task.sleep(for: .milliseconds(350)) }
            model?.padShowProfile(user)
        }
    }
",
        ),
        // Members, like the topic, live outside the toolbar item so rebuilding it does not close them. These run after the member rules, which anchor on the original text.
        // The topic popover's open flag lives outside the toolbar item, which is rebuilt as its content changes,
        // and the whole padded title is the tap target.
        text(
            r"    @State private var isTopicPresented = false\n",
            r"    @Bindable private var topicPresentation = PadTopicPresentation.shared
",
        ),
        text(
            r"if presentation[.]topic != nil [{] isTopicPresented[.]toggle\(\) [}]",
            "if presentation.topic != nil { topicPresentation.isPresented.toggle() }",
        ),
        text(r"isPresented: \$isTopicPresented,", "isPresented: $topicPresentation.isPresented,"),
        text(
            r"[.]onChange\(of: presentation[.]title\) [{] isTopicPresented = false [}]",
            ".onChange(of: presentation.title) { topicPresentation.isPresented = false }",
        ),
        // A phone keeps the topic a small popover grown out of the title, rather than adapting it to a sheet.
        text(
            r"(        [.]interfaceScaleRoot\(\)\n)(    [}]\n[}]\n\n/// Friends categories)",
            r"\g<1>        .presentationCompactAdaptation(.popover)
\g<2>",
        ),
        // The phone's toolbar pill is a touch target and the main place the conversation is named, so it reads larger.
        text(
            r"        self[.]textSize = textSize\n",
            r"        self.textSize = textSize + 3
",
        ),
        text(
            r"(                DirectMessageAvatar\(\n                    channel: avatarChannel,\n                    size: )24,",
            r"\g<1>32,",
        ),
        text(
            r"(    private func padCollapseSidebar\(\) [{]\n)",
            r"\g<1>        PadLayout.forModel(model).drawerIsOpen = false
",
        ),
        // The upload progress panel floats over the workspace, so it is Liquid Glass rather than a shadowed material.
        text(
            r"[.]background\([.]regularMaterial, in: RoundedRectangle\(cornerRadius: InterfaceScale[.]metric\(16\)\)\)\n\s+[.]shadow\(radius: InterfaceScale[.]metric\(18\)\)",
            ".glassEffect(.regular, in: .rect(cornerRadius: InterfaceScale.metric(16)))",
        ),
        // Opaque columns would hide the theme's gradient, leaving only its tinted surfaces.
        text(
            r"[.]interfaceScaleRoot\(\)(\n *[.]opacity\(model[.]isSwitchingAccounts [?] 0 : 1\))",
            r".interfaceScaleRoot()
            .containerBackground(.clear, for: .navigation)\g<1>",
        ),
        text(
            r#"[.]navigationTitle\(""\)"#,
            r".containerBackground(.clear, for: .navigation)
            \g<0>",
        ),
        text(
            r"(    @State private var columnVisibility: NavigationSplitViewVisibility = [.]all\n)",
            r"\g<1>    @State private var padWindowIsNarrow = false
    @State private var padWindowWidth: CGFloat = 0
",
        ),
        text(
            "selection: [$]model[.]channelSidebarSelection,",
            r"selection: Binding(
                        get: { model.channelSidebarSelection },
                        set: { model.channelSidebarSelection = $0; padCollapseSidebar() }
                    ),",
        ),
        text(
            r"[.]interfaceScaleRoot\(\)(\n( *)[.]onGeometryChange\(for: CGFloat[.]self\) [{] proxy in\n *proxy[.]frame\(in: [.]global\)[.]minX)",
            r".interfaceScaleRoot()
\g<2>.frame(width: padWindowIsNarrow && columnVisibility != .detailOnly ? padWindowWidth : nil, alignment: .leading)
\g<2>.frame(maxWidth: .infinity, alignment: .leading)
\g<2>.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { PadLayout.forModel(model).detailWidthChanged($0, model: model) }\g<1>",
        ),
        text(
            r"[.]environment\(\\[.]composerDropInteraction, composerDropInteraction\)",
            r".modifier(PadConversationFollower(model: model))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { padWindowWidthChanged($0) }
        \g<0>",
        ),
        text(
            r"\s*[.]frame\(\s*minWidth: InterfaceScale[.]windowLength\(860, axis: [.]horizontal\),\s*minHeight: InterfaceScale[.]windowLength\(600, axis: [.]vertical\)\s*\)",
            "",
        ),
        text(
            r"(                MemberInspectorToolbarButton\(model: model\)\n            [}]\n)(        [}]\n        [.]titlebarButtons\(\))",
            r"\g<1>            ConversationOverflowToolbarMenu(
                model: model,
                pinsChannelID: pinsChannelID,
                offersThreads: offersThreads,
                presentsPanels: presentsPanels,
                gathersEverything: true,
                privateChannel: selectedPrivateChannel
            )
\g<2>",
        ),
        // A toolbar item is offered more width than the bar has, so on a phone the full row "fits" and squeezes the title under it.
        text(
            r"(?s)(private func fullWidthTitlebarActions\([^\n]*-> some View [{]\n)(        HStack\(spacing: ChatChromeMetrics[.]toolbarItemEdgeInset\) [{].*?\n        [}])\n(        [.]titlebarButtons\(\))",
            r"\g<1>        ViewThatFits(in: .horizontal) {
        if UIDevice.current.userInterfaceIdiom != .phone {
\g<2>
        }
            HStack(spacing: ChatChromeMetrics.toolbarItemEdgeInset) {
                ConversationOverflowToolbarMenu(model: model, pinsChannelID: thread.id, offersThreads: false, presentsPanels: presentsPanels, gathersEverything: true)
                ThreadActionsToolbarMenu(model: model, thread: thread, surface: .fullView)
            }
        }
\g<3>",
        ),
        text(
            r"[.]navigationSplitViewColumnWidth\(\s*min: ChatChromeMetrics[.]serverRailWidth",
            r".toolbar(removing: .sidebarToggle)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { if UIDevice.current.userInterfaceIdiom != .phone { padSidebarToggle } } }
            .navigationTitle(sidebarDisplayName)
            .ignoresSafeArea(.container, edges: padNavigationLayout == .tabs ? [] : .bottom)
            .toolbarTitleDisplayMode(.inline)
            \g<0>",
        ),
        // The server name is the sidebar page's own title on a phone, not an overlay on the conversation.
        text(
            r"(                if columnVisibility != [.]detailOnly) [{]\n(                    if model[.]isSwitchingAccounts [{]\n                        SkeletonShimmerTimeline)",
            r"\g<1>, UIDevice.current.userInterfaceIdiom != .phone {
\g<2>",
        ),
        // A phone has room for the search button and "»" only; the Back button already reopens the sidebar.
        text(
            r#"(?s)(// A narrow conversation keeps Members and gathers the rest into "[»]"[.]\n        return ViewThatFits\(in: [.]horizontal\) [{]\n)(            HStack.*?\n            [}]\n            HStack.*?\n            [}]\n)(            ConversationOverflowToolbarMenu\()"#,
            r"\g<1>            if UIDevice.current.userInterfaceIdiom != .phone {
\g<2>            }
\g<3>",
        ),
        // A phone DM keeps its voice call in the toolbar, sharing one capsule with "»", which holds the video call,
        // so the name keeps the width.
        text(
            r"(            )(ConversationOverflowToolbarMenu\(\n +model: model,\n +pinsChannelID: pinsChannelID,\n +offersThreads: offersThreads,\n +presentsPanels: presentsPanels,\n +gathersEverything: true,\n +)privateChannel: selectedPrivateChannel(\n +\)\n)(        [}]\n        [.]titlebarButtons\(\))",
            r"\g<1>if UIDevice.current.userInterfaceIdiom == .phone {
\g<1>    HStack(spacing: 0) {
\g<1>        conversationCallActions
\g<1>        \g<2>privateChannel: selectedPrivateChannel\g<3>\g<1>    }
\g<1>    .titlebarButtons(grouped: true)
\g<1>    .glassEffect(.regular.interactive(), in: Capsule())
\g<1>} else {
\g<1>    \g<2>privateChannel: selectedPrivateChannel\g<3>\g<1>}
\g<4>",
        ),
        with(r#"(?s)(\n        )(Button [{]\n            Task [{]\n                if model[.]joinablePrivateCall\(in: channel[.]id\) != nil [{]\n                    await model[.]joinPrivateCall\(in: channel, withVideo: true\).*?Join Ongoing Call with Video\"\n        [)]\n)"#, |m| {
            let body = format!("        {}", &m[2]);
            let indented: String = body
                .split_inclusive('\n')
                .map(|line| if line.trim().is_empty() { line.to_owned() } else { format!("    {line}") })
                .collect();
            format!("{}if UIDevice.current.userInterfaceIdiom != .phone {{\n{indented}        }}\n", &m[1])
        }),
        // Beside a DM's call buttons a phone's title has room for the name alone, not the handle under it.
        text(
            r"(                    [.]lineLimit\(1\)\n                )if let subtitle [{]",
            r"\g<1>if let subtitle, UIDevice.current.userInterfaceIdiom != .phone {",
        ),
        text(
            "(                    size: UIDevice[.]current[.]userInterfaceIdiom == [.]phone [?] )32( : 24,)",
            r"\g<1>28\g<2>",
        ),
        text(
            r"(            [)]\n            [.]padding\([.]horizontal, )8(\)\n            [.]padding\([.]vertical, 5\)\n        [}]\n        [.]allowsHitTesting\(presentation[.]topic)",
            r"\g<1>2\g<2>",
        ),
        // The split view's own view is opaque unless told otherwise; told only through its columns, it now and then came up white over the theme.
        text(
            r#"(\n( +)[.]containerBackground\([.]clear, for: [.]navigation\)\n +[.]navigationTitle\(\"\"\))"#,
            r"\g<1>
\g<2>.containerBackground(.clear, for: .navigationSplitView)",
        ),
        text(
            r"[.]toolbar [{]\s*detailToolbar\s*[}]",
            r#".toolbar {
                detailToolbar
                ToolbarItem(placement: .topBarLeading) { if columnVisibility == .detailOnly, UIDevice.current.userInterfaceIdiom != .phone { padSidebarToggle } }
                ToolbarItem(id: "pad-search") { PadToolbarSearchField(model: model) }
                    .sharedBackgroundVisibility(PadToolbarSearch.shared.isVisible && PadToolbarSearch.shared.alpha >= 0.5 && !PadLayout.forModel(model).collapsesSearch ? .visible : .hidden)
            }"#,
        ),
        text(
            r"\n +[.]modifier\(MessageSearchToolbarModifier\(\s*model: model,\s*search: search,\s*prompt: prompt\s*\)\)",
            "",
        ),
        // Below the real toolbar row: on iPadOS that row is inside the split view, not above the root.
        text(
            r"[.]padding\([.]trailing, toolbarMetrics[.]trailingInset\)",
            r".onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { PadToolbarSearch.shared.autocompleteFrame = $0 }
                    .padding(.trailing, toolbarMetrics.trailingInset)
                    .padding(.top, toolbarMetrics.bottomInset)
                    .ignoresSafeArea()",
        ),
        // A background on a toolbar button is not dependably installed on iPadOS, so the
        // panels anchor from outside the toolbar, under their buttons.
        text(
            r"(?s)\s*[.]background [{]\s*StableAnchoredPopoverPresenter\(\s*isPresented: model[.](?:inbox|pinnedMessages)[.]isPresented,.*?[.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity\)\s*[}]",
            "",
        ),
        text(
            r"([.]overlay\(alignment: [.]topLeading\) [{]\s*ZStack\(alignment: [.]topLeading\) [{]\s*SakuraCordTextInputAccentBridge)",
            r".overlay(alignment: .topTrailing) { padToolbarPanels }
        \g<1>",
        ),
        text(
            "(    @ViewBuilder private var workspace: some View [{])",
            r#"    private func padCollapseSidebar() {
        guard padWindowIsNarrow, columnVisibility != .detailOnly else { return }
        withAnimation(model.animates(.sidebar) ? .spring(ChatChromeMetrics.sidebarSpring) : nil) {
            columnVisibility = .detailOnly
        }
    }

    /// A window too narrow for both shows the sidebar on request, over the conversation.
    private func padWindowWidthChanged(_ width: CGFloat) {
        guard width > 0 else { return }
        padWindowWidth = width
        let isNarrow = width < ChatChromeMetrics.serverRailWidth + InterfaceScale.metric(590)
        guard isNarrow != padWindowIsNarrow else { return }
        padWindowIsNarrow = isNarrow
        columnVisibility = isNarrow ? .detailOnly : .all
    }

    private var padSidebarToggle: some View {
        Button {
            withAnimation(model.animates(.sidebar) ? .spring(ChatChromeMetrics.sidebarSpring) : nil) {
                columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
            }
        } label: {
            Label("Toggle Sidebar", systemImage: "sidebar.leading")
        }
    }

    private var padToolbarPanels: some View {
        let searchEdge = toolbarSearchFieldMetrics.trailingInset + ChatChromeMetrics.toolbarSearchMaximumFieldWidth
        return ZStack(alignment: .topTrailing) {
            StableAnchoredPopoverPresenter(
                isPresented: !usesWorkspaceTitlebar && model.inbox.isPresented
                    && (padNavigationLayout == .classic
                        || (padCompactColumn == .detail && !PadLayout.forModel(model).drawerIsOpen)),
                configuration: .toolbarPanel,
                onDismiss: model.dismissInbox,
                // Cleared as the panel starts closing, so an update during its fade does not reopen it.
                onWillDismiss: model.dismissInbox
            ) { InboxPopoverView(model: model) }
            .frame(width: 44, height: 1)
            .padding(.trailing, searchEdge + 105)

            StableAnchoredPopoverPresenter(
                isPresented: !usesWorkspaceTitlebar && model.pinnedMessages.isPresented,
                configuration: .toolbarPanel,
                onDismiss: model.dismissPinnedMessages,
                onWillDismiss: model.dismissPinnedMessages
            ) { PinnedMessagesPopoverView(model: model) }
            .frame(width: 44, height: 1)
            .padding(.trailing, searchEdge + 57)
        }
        .padding(.top, toolbarSearchFieldMetrics.bottomInset)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

\g<1>"#,
        ),
        // The drawer navigation style lays the workspace over a second copy of the sidebar,
        // so the sidebar is shared, and a drawer workspace starts on its conversation.
        text(
            r"(?s)(    @ViewBuilder private var workspaceContent: some View [{]\n        @Bindable var model = model\n        NavigationSplitView\(columnVisibility: [$]columnVisibility)\) [{]\n(            HStack\(spacing: 0\) [{]\n                ServerRailContainer.*?            [.]toolbarTitleDisplayMode\([.]inline\)\n)",
            r"    private var padSidebar: some View {
\g<2>    }

    @ViewBuilder private var padNavigationSidebar: some View {
        if padNavigationLayout == .tabs {
            PadTabsRoot(model: model, compactColumn: $padCompactColumn) { padSidebar }
        } else {
            padSidebar
        }
    }

\g<1>, preferredCompactColumn: $padCompactColumn) {
            padNavigationSidebar
",
        ),
        text(
            r"HStack[(]spacing: 0[)] [{](\n +ServerRailContainer[(])",
            "padSidebarLayout {\\g<1>",
        ),
        text(
            r"(    @State private var columnVisibility: NavigationSplitViewVisibility = [.]all\n)(    @State private var padWindowIsNarrow)",
            r"\g<1>    @State private var padCompactColumn: NavigationSplitViewColumn = .sidebar
    @AppStorage(PadNavigationLayout.storageKey) private var padNavigationLayout = PadNavigationLayout.classic
    private var padSidebarLayout: AnyLayout {
        padNavigationLayout == .tabs ? AnyLayout(ZStackLayout(alignment: .bottom)) : AnyLayout(HStackLayout(spacing: 0))
    }
\g<2>",
        ),
        text(
            r#"(            [.]containerBackground\([.]clear, for: [.]navigation\)\n            [.]navigationTitle\(\"\"\)\n)"#,
            r"\g<1>            .modifier(PadDrawerDetailChrome(model: model))
",
        ),
        text(
            r"(        [.]modifier\(PadConversationFollower\(model: model\)\))",
            r#"        .modifier(PadDrawerHost(model: model, compactColumn: $padCompactColumn) { padNavigationSidebar })
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PadOpenAccountSwitcher"))) { _ in
            showAccountSwitcher = true
        }
\g<1>"#,
        ),
        // The workspace titlebar sits in the window, so it fades out as the drawer slides the conversation away.
        // It stays mounted, since rebuilding it on every close made the title pills appear late.
        text(
            r"(            [.]background [{]\n                if usesWorkspaceTitlebar)( [{]\n                    WorkspaceTitlebar\()",
            r"\g<1>, UIDevice.current.userInterfaceIdiom != .phone || padCompactColumn == .detail || PadNavigationStyle.opensServersOnList\g<2>",
        ),
        text(
            r"(showsSearch: model[.]showsWorkspaceMessageSearch \|\| model[.]showsLocalToolbarSearch)(\n\s+\)\n\s+[.]frame\(width: 0, height: 0\))",
            r"\g<1>,
                        drawerOffset: PadLayout.forModel(model).drawerOffset,
                        drawerProgress: PadLayout.forModel(model).drawerProgress,
                        coveredByMediaViewer: model.mediaViewerPresentation != nil,
                        leadingBarItems: PadDrawerDetailChrome.leadingBarItems(model)\g<2>",
        ),
        // The pad search item joins the toolbar on Browse Channels; at low priority the switch was dropped then, with no way back.
        text(
            r"(                    if width > 0 [{] customizationModePickerWidth = width [}]\n                [}]\n            [}]\n)            [.]visibilityPriority\([.]low\)\n",
            r"\g<1>",
        ),
        // A phone's principal toolbar slot is narrower than "Customize | Browse Channels", which clipped the switch.
        text(
            r#"(                    Text\("Customize"\)[.]tag\(false\)\n                    )Text\("Browse Channels"\)"#,
            r#"\g<1>Text(UIDevice.current.userInterfaceIdiom == .phone ? "Browse" : "Browse Channels")"#,
        ),
        text(
            r"(            [.]navigationTitle\(sidebarDisplayName\)\n)",
            r#"\g<1>            .modifier(PadServerAdminHost(model: model))
            .padSidebarTitle(sidebarDisplayName, isServer: selectedGuild != nil) {
                // The phone's conversation toolbar has no room for Inbox; Messages is where it belongs.
                if selectedGuild == nil {
                    Button {
                        if model.inbox.isPresented { model.dismissInbox() } else { model.presentInbox() }
                    } label: {
                        Image(systemName: model.inbox.isPresented ? "tray.fill" : "tray")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("Inbox")
                }
            } trailing: {
                PadDirectMessageSearch(model: model)
            } actions: {
                PadServerAdminButtons(model: model)
            }
            .modifier(PadInviteMenuHost(model: model))
"#,
        ),
    ]),
    // The search field is a UITextField, which macOS's check would miss, sending typing to the composer.
    // Quick Look's macOS view does not exist on iPadOS; its controller is the equivalent.
    ("MediaViewerFile.swift", &[
        // Fixed widths from the Mac overflow a phone-width screen.
        text(
            r"frame\(width: InterfaceScale[.]metric\(400\)\)",
            "frame(width: min(InterfaceScale.metric(400), UIScreen.appBounds.width - 24))",
        ),
        text("(?m)^import QuickLookUI$", "import QuickLook"),
        text(
            r"(?s)private struct MediaViewerQuickLook: NSViewRepresentable [{].*?\n[}]\n",
            r"private struct MediaViewerQuickLook: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url
        controller.reloadData()
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL

        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in _: QLPreviewController) -> Int { 1 }

        func previewController(_: QLPreviewController, previewItemAt _: Int) -> any QLPreviewItem {
            url as NSURL
        }
    }
}
",
        ),
    ]),
    // Siri can act on the message a banner is about, such as "mark that as unread".
    ("NativeNotificationService.swift", &[
        text(
            r"(?m)^import AppKit\n",
            r"import AppIntents
import AppKit
",
        ),
        text(
            r"(?s)(            guildID: message[.]guildID [?][?] channel[?][.]guildID,\n.*?[)][.]userInfo\n)",
            r"\g<1>        content.appEntityIdentifiers = [
            EntityIdentifier(for: MessageEntity.self, identifier: MessageEntity.id(channelID: message.channelID, messageID: message.id)),
        ]
",
        ),
    ]),
    ("NativeTimelineModels.swift", &[
        text(r"fullRate\(on screen: NSScreen[?]\)", "fullRate(on screen: UIScreen?)"),
    ]),
    // Window coordinates run downward here, and the toolbar is inside the split view.
    ("ToolbarObscuredScrollerInset.swift", &[
        text("frameInWindow[.]maxY - window[.]contentLayoutRect[.]maxY", "UIWindow.ak_toolbarBottomY - frameInWindow.minY"),
        text(
            r"styleMask[.]contains\([.]fullSizeContentView\) && locationInWindow[.]y > contentLayoutRect[.]maxY",
            "locationInWindow.y < UIWindow.ak_toolbarBottomY",
        ),
    ]),
    ("NativeForumBoardView.swift", &[
        text(r"\binteractions\b", "boardInteractions"),
        text("frameInWindow[.]maxY - window[.]contentLayoutRect[.]maxY", "UIWindow.ak_toolbarBottomY - frameInWindow.minY"),
    ]),
    // A UIScrollView is its own clip view, and vertical-only content has no sideways drift to pin.
    ("NativeMessageTimelineView.swift", &[
        // The rows ride up and down with the composer as the keyboard moves, wherever the reader is.
        text(
            r"( *)context[.]coordinator[.]update\(parent: self, scrollView: scrollView\)\n",
            r"\g<1>scrollView.holdsBottomEdge = conversation.composerDestination != nil
\g<0>",
        ),
        text(
            r"(?s)/// Keeps the timeline's horizontal scroll position at zero[.].*?final class NativeTimelineClipView: NSClipView [{].*?\n[}]\n",
            "",
        ),
        text(
            r"\n *// The timeline only scrolls vertically, wherever it is placed[.]\n *scrollView[.]contentView = NativeTimelineClipView\(\)",
            "",
        ),
    ]),
    ("FileTypeIconCache.swift", &[
        text(
            r"NSWorkspace[.]shared[.]icon\(for: type\)[.]draw\(in: (CGRect\(x: 0, y: 0, width: pixels, height: pixels\))\)",
            r"if let icon = AKFileTypeIcon.cgImage(for: type) { context.draw(icon, in: \g<1>) }",
        ),
    ]),
    ("ForumBoardAccessibility.swift", &[
        text(
            r"subviews = subviews[.]filter [{] !\([$]0 is ForumBoardAccessibilityProxyView\) [}] [+] ordered",
            "for proxy in ordered { addSubview(proxy) }",
        ),
    ]),
    ("ForumChannelView.swift", &[
        text(
            r"minHeight: InterfaceScale[.]metric\(300\)\)\n",
            r"\g<0>                .presentationBackground { SakuraCordThemeBackground() }
",
        ),
        // A custom emoji drawn by a layer-backed view inside a chip's glass leaves its slot blank; SwiftUI drawing shows it.
        text(
            r"(maximumPixelDimension: max\(1, Int\(\(\(size [+] 4\) [*] 2\)[.]rounded\(\.up\)\)\),\n)(\s+\)\n\s+[.]frame\(width: size, height: size\))",
            r"\g<1>                usesSwiftUIRendering: true
\g<2>",
        ),
        // The post composer is a bare hosting view, so SwiftUI's fileImporter has nothing to present from; the open panel presents from the window.
        text(
            "addAttachments: [{] showsFileImporter = true [}]",
            r"addAttachments: {
                        let panel = NSOpenPanel()
                        panel.allowsMultipleSelection = true
                        panel.begin { if $0 == .OK { addAttachments(panel.urls) } }
                    }",
        ),
        // A phone is too narrow for search, tags, sort and New Post in one row, which squeezed the tags to a sliver.
        text(
            r"(    var body: some View [{]\n)(        HStack[(]spacing: InterfaceScale[.]metric[(]10[)][)] [{]\n            // A side chat[\s\S]*?        [.]frame[(]height: InterfaceScale[.]metric[(]50[)][)]\n)(    [}]\n[}]\n\n/// The forum's tags on one line)",
            r"\g<1>        if UIDevice.current.userInterfaceIdiom == .phone {
            VStack(spacing: 0) {
                HStack(spacing: InterfaceScale.metric(10)) {
                    ForumSearchField(text: $searchText)
                        .onChange(of: searchText) { _, value in model.updateForumSearch(value) }
                    ForumNewPostButton(isEnabled: model.canCreateForumPosts) { presentsComposer = true }
                }
                .frame(height: InterfaceScale.metric(46))
                HStack(spacing: InterfaceScale.metric(10)) {
                    ForumTagStrip(model: model, channel: channel).id(channel.id)
                    ForumSortMenu(model: model)
                }
                .frame(height: InterfaceScale.metric(46))
            }
            .padding(.horizontal, InterfaceScale.metric(14))
        } else {
\g<2>        }
\g<3>",
        ),
        // Fixed widths from the Mac overflow a phone-width screen.
        text(
            r"frame\(minWidth: InterfaceScale[.]metric\(480\), minHeight: InterfaceScale[.]metric\(300\)\)",
            "frame(minWidth: min(InterfaceScale.metric(480), UIScreen.appBounds.width - 24), minHeight: InterfaceScale.metric(300))",
        ),
        // At a phone's width the full search field leaves the tag strip a sliver.
        text(
            r"[.]frame\(minWidth: InterfaceScale[.]metric\(100\), maxWidth: InterfaceScale[.]metric\(220\)\)",
            ".frame(minWidth: InterfaceScale.metric(100), maxWidth: InterfaceScale.metric(150))",
        ),
        text("geometry[.]containerSize", "geometry.container__KEEPSize"),
        // Tags scroll beneath the Sort and New Post glass, so their edge fade sits under those buttons instead of in the gap before them.
        text(
            r"(    @Binding var searchText: String\n    @Binding var presentsComposer: Bool\n)",
            r"\g<1>    @State private var controlsWidth: CGFloat = 0
",
        ),
        text(
            r"( *)ForumTagStrip\(model: model, channel: channel\)\n *[.]id\(channel[.]id\)\n *ForumSortMenu\(model: model\)\n *(ForumNewPostButton\(isEnabled: model[.]canCreateForumPosts\) [{] presentsComposer = true [}])\n",
            r"\g<1>ZStack(alignment: .trailing) {
\g<1>    ForumTagStrip(model: model, channel: channel)
\g<1>        .id(channel.id)
\g<1>        .safeAreaPadding(.trailing, controlsWidth)
\g<1>    HStack(spacing: InterfaceScale.metric(10)) {
\g<1>        ForumSortMenu(model: model)
\g<1>        \g<2>
\g<1>    }
\g<1>    .onGeometryChange(for: CGFloat.self) { $0.size.width + InterfaceScale.metric(10) } action: { controlsWidth = $0 }
\g<1>}
",
        ),
    ]),
    // A post's pane is already the full view on a phone.
    ("ThreadActionsMenu.swift", &[
        text(
            r#"if surface == [.]sidePane [{]\n( *sections[.]append\(\[ThreadMenuEntry\(\n *id: \"full-view\")"#,
            r"if surface == .sidePane, UIDevice.current.userInterfaceIdiom != .phone {
\g<1>",
        ),
        // The phone's menu card is headed by the thread's name, so it is clear which thread the actions are for.
        text(
            r"(    let sections: \[\[ThreadMenuEntry\]\]\n)",
            r#"\g<1>    var title = ""
"#,
        ),
        text(
            r"(        if !destructive[.]isEmpty [{] sections[.]append\(destructive\) [}]\n        self[.]sections = sections\n)",
            r"\g<1>        title = thread.name
",
        ),
        with(r"        let menu = NSMenu\(\)\n        menu[.]autoenablesItems = false\n        for \(index, section\)", |m| m[0].replace("NSMenu()", "NSMenu(title: actionsMenu.title)")),
    ]),
    ("NativeTimelineCodeCopyControl.swift", &[
        text("guard let layer else [{] return [}]", "guard let layer: CALayer = layer else { return }"),
    ]),
    ("NativeTimelineCanvasDictionaryLookup.swift", &[
        text("override func pressureChange", "func pressureChange"),
    ]),
    // A bitmap context's origin is at the bottom, and UIKit draws text for one at the top.
    ("MediaViewer.swift", &[
        text(
            r"(            saveToDefaultFolder: [{] save\(item, to: [.]defaultFolder\) [}])\n",
            r"\g<1>,
            saveToPhotos: item.canSaveToPhotos ? { save(item, to: .photos) } : nil
",
        ),
        // The Mac leaves room for the window's buttons and the previous/next arrows; a phone has neither.
        text("horizontalInset: 66,", "horizontalInset: 0,"),
        text(
            r"(MediaViewerHeader\((?:.|\n)*?\n +[.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity, alignment: [.]topLeading\)\n +)[.]padding\([.]leading, InterfaceScale[.]metric\(72\)\)",
            r"\g<1>.padding(.leading, 16)
                    .padding(.trailing, 170)",
        ),
        // The overlay ignores the safe area, so its top chrome would sit under the status bar and Dynamic Island.
        text(r"(\.padding\(\n\s+\.top,\n\s+MediaViewerTopChromeMetrics\.outerPadding)", r"\g<1> + PadSafeArea.top"),
        text(
            r"topInset: MediaViewerTopChromeMetrics\.mediaTopInset",
            "topInset: MediaViewerTopChromeMetrics.mediaTopInset + PadSafeArea.top",
        ),
        // At the bottom, a tall video's scrubber sat in the home indicator's swipe zone, so dragging it switched apps; so did the thumbnails.
        text(
            "bottomInset: presentation[.]items[.]count > 1 [?] 82 : 14,",
            "bottomInset: (presentation.items.count > 1 ? 82 : 30) + PadSafeArea.bottom,",
        ),
        text(
            r"[.]padding\([.]bottom, InterfaceScale[.]metric\(14\)\)",
            ".padding(.bottom, InterfaceScale.metric(14) + PadSafeArea.bottom)",
        ),
        text("presentation[.]items[.]count > 1 [?] 86 : 22", "presentation.items.count > 1 ? 86 + PadSafeArea.bottom : 22"),
        text(
            r"[.]onExitCommand\(perform: close\)",
            r".modifier(PadMediaArrowKeys(move: move))
        \g<0>",
        ),
        // A tap on the image hides the controls and thumbnails (PadMediaArrowKeys).
        text(
            r"(private struct MediaViewerChromePresentationEffect: ViewModifier [{]\n)((?:.|\n)*?        let presentationProgress = isVisible)",
            r"\g<1>    @Environment(\.padMediaChromeHidden) private var padChromeHidden
\g<2> && !padChromeHidden",
        ),
    ]),
    ("ConnectionBrand.swift", &[
        text(
            r"let resourceURL = Bundle[.]module[.]url\(",
            r#"let resourceURL = Bundle.module.url(forResource: "pad-\(resourceName)", withExtension: "png", subdirectory: "ConnectionIconsPNG") ?? Bundle.module.url(forResource: "pad-\(resourceName)", withExtension: "png") ?? Bundle.module.url("#,
        ),
    ]),
    // A foreground window is often not the one being read on iPadOS, and banners show over it.
    ("AppModelNotifications.swift", &[
        text(
            r"appIsActive: applicationIsActive\n",
            r"appIsActive: false
",
        ),
        // The channel list leaves out channels the user can't see; their messages shouldn't notify either.
        text(
            r"(        guard message[.]type != [.]call else [{] return [}]\n)",
            r"\g<1>        guard !hiddenChannelIDs.contains(message.channelID) else { return }
",
        ),
    ]),
    ("YouTubePlayerView.swift", &[
        // Without this iOS takes the video fullscreen the moment it plays.
        text(
            r"(        configuration[.]mediaTypesRequiringUserActionForPlayback = \[\]\n)",
            r"\g<1>        configuration.allowsInlineMediaPlayback = true
",
        ),
        // iOS pauses a video when it leaves fullscreen; resume what was playing.
        text(
            r"(        function onYouTubeIframeAPIReady\(\) [{]\n)",
            r"        let wasPlaying = false;
        document.addEventListener('webkitfullscreenchange', () => {
            if (document.webkitFullscreenElement) { wasPlaying = player && player.getPlayerState() === 1; return; }
            if (wasPlaying) setTimeout(() => player.playVideo(), 300);
        });
\g<1>",
        ),
    ]),
    ("ComposerAttachmentTray.swift", &[
        // A finger can't hover, so the tile's actions stay showing.
        text("@State private var isHovered = false", "@State private var isHovered = true"),
        text("isHovered = hovering [}]", "isHovered = true }"),
    ]),
    ("ForumAttachmentViews.swift", &[
        // A finger can't hover, so the tile's actions stay showing.
        text("@State private var isHovered = false", "@State private var isHovered = true"),
        text("isHovered = hovering [}]", "isHovered = true }"),
        // Interactive glass lights a circle under the finger, which read as a stray round button inside the square tile.
        text(
            r"[.]regular[.]interactive\(\),\n(\s+in: ConcentricRectangle\(cornerRadius: InterfaceScale[.]metric\(14\))",
            r".regular,
\g<1>",
        ),
    ]),
    ("ProfileStylesControls.swift", &[
        // The decoration is previewed on the person's own picture, not a blank disc.
        text(
            r#"DecoratedAvatarView\(name: "", avatarURL: nil, decorationURL: profile[.]user[.]avatarDecorationURL"#,
            "DecoratedAvatarView(name: profile.displayName, avatarURL: profile.avatarURL, decorationURL: profile.user.avatarDecorationURL",
        ),
    ]),
    ("ProfileEditorSaveBar.swift", &[
        text(
            "view[.]saveButton[.]bezelColor = SakuraCordAccentColor[.]nsColor",
            "view.saveButton.bezelColor = NSColor(PadAccent.vivid)",
        ),
        // The full sentence is cut to a few letters beside two buttons on a phone, in text too small to read.
        text(
            r#"(\"Careful — you have unsaved changes!\")"#,
            r#"UIDevice.current.userInterfaceIdiom == .phone ? "Unsaved changes" : \g<1>"#,
        ),
        text(
            r"message[.]font = [.]interfaceSystemFont\(ofSize: NSFont[.]smallSystemFontSize\)",
            "message.font = .interfaceSystemFont(ofSize: 15)",
        ),
    ]),
    // Diagnostics and issue reports name the device and system the app actually runs on.
    ("DiagnosticsSettingsPage.swift", &[
        // Shake to report is the phone's own; its switch sits with the other reporting controls.
        text(r"(            statusSection\n)", r"\g<1>            PadBugReportSettingsSection()
"),
        text(
            r#"Text\("macOS \\\(summary[.]system[.]macOSVersion\)"\)"#,
            r#"Text("\(UIDevice.current.systemName) \(summary.system.macOSVersion)")"#,
        ),
        text(r#"Text\("Mac"\)"#, "Text(UIDevice.current.model)"),
    ]),
    ("IssueReportDiagnostics.swift", &[
        text(r#""macOS " [+] processInfo"#, r#"UIDevice.current.systemName + " " + processInfo"#),
    ]),
    // On iOS hw.model is the board ("D64AP"); hw.machine is the model ("iPhone14,3").
    ("CurrentMacHardware.swift", &[
        text(r#""hw[.]model""#, r#""hw.machine""#),
    ]),
    ("MediaViewerContent.swift", &[
        // The window's stage pan handles the swipe down, from beside a small picture too.
        text(r"\n *[.]simultaneousGesture\(swipeDownDismissal\)", ""),
        text(
            r"([.]id\(playback\)\n +[.]frame\(width: fittedSize[.]width, height: fittedSize[.]height\)\n)( +)",
            r"\g<1>\g<2>.clipShape(ConcentricRectangle.curve(18))
\g<2>",
        ),
        text("@GestureState private var liveMagnification", "@State private var liveMagnification"),
        text(
            "@GestureState private var liveTranslation",
            r"/// Where the pinch began, from the image's centre, so the image grows around the fingers rather than its centre.
    @State private var pinchFocus: CGSize?
    @State private var liveTranslation",
        ),
        // Typed locals keep the offset's arithmetic within the type checker's time limit.
        text(
            r"( *)let proposedOffset = CGSize\(\n",
            r"\g<1>let focus: CGSize = pinchFocus ?? .zero
\g<1>let focusShift: CGFloat = 1 - effectiveScale / scale
\g<0>",
        ),
        text(
            r"(width: offset[.]width \+ liveTranslation[.]width)(,\s*height: offset[.]height \+ liveTranslation[.]height)",
            r"\g<1> + focus.width * focusShift\g<2> + focus.height * focusShift",
        ),
        text(r#"(?s)\n *[.]gesture\(\s*MagnifyGesture\(\).*?(\n *[.]accessibilityLabel\(\"Media image\"\))"#, r"\g<1>"),
        text(
            r"( *)MediaViewerTrackpadPanBridge\(\n",
            r"                PadMediaZoomGestures(
                    imageFrame: transformedFrame,
                    isZoomed: effectiveScale > 1,
                    magnifyChanged: { magnification, location in
                        if pinchFocus == nil {
                            pinchFocus = CGSize(width: location.x - transformedFrame.midX, height: location.y - transformedFrame.midY)
                        }
                        liveMagnification = magnification
                        guard MediaViewerInteractionModel.isAtMinimumScale(scale), magnification < 1 else {
                            updatePinchDismissal(magnification: 1)
                            return
                        }
                        updatePinchDismissal(magnification: magnification)
                    },
                    magnifyEnded: { magnification, _ in
                        defer { pinchFocus = nil }
                        liveMagnification = 1
                        // The pan's movement so far is part of the offset committed below.
                        liveTranslation = .zero
                        if MediaViewerInteractionModel.isAtMinimumScale(scale), magnification < 1,
                           finishPinchDismissal(magnification) { return }
                        interaction.commitScale(scale * magnification)
                        interaction.commitOffset(MediaViewerLayoutPolicy.clampedOffset(
                            effectiveOffset, scale: scale * magnification,
                            fittedSize: fittedSize, availableSize: availableSize
                        ))
                    },
                    dragChanged: { if effectiveScale > 1 { liveTranslation = $0 } },
                    dragEnded: { translation in
                        liveTranslation = .zero
                        interaction.commitOffset(MediaViewerLayoutPolicy.clampedOffset(
                            // Read live: a pan ending with a pinch still holds this render's pre-pinch scale, and
                            // clamping at that scale put the image back in the middle.
                            CGSize(width: interaction.offset.width + translation.width, height: interaction.offset.height + translation.height),
                            scale: interaction.scale, fittedSize: fittedSize, availableSize: availableSize
                        ))
                    },
                    doubleTapped: interaction.toggleZoom,
                    dismissChanged: { updatePinchDismissal(magnification: $0) },
                    dismissEnded: { _ = finishPinchDismissal($0) }
                )
                .frame(width: availableSize.width, height: availableSize.height)
                .allowsHitTesting(false)

\g<0>",
        ),
    ]),
    ("NativeEmojiPickerRow.swift", &[
        text(
            r"(NSGraphicsContext[.]current[?][.]cgContext[.]clear\(CGRect\(x: 0, y: 0, width: cell, height: cell\)\)\n)( *)text[.]draw\(at: CGPoint\(x: \(cell - size[.]width\) / 2, y: \(cell - size[.]height\) / 2 [+] 1\)\)",
            r"\g<1>\g<2>NSGraphicsContext.current?.cgContext.translateBy(x: 0, y: cell)
\g<2>NSGraphicsContext.current?.cgContext.scaleBy(x: 1, y: -1)
\g<2>text.draw(at: CGPoint(x: (cell - size.width) / 2, y: (cell - size.height) / 2 - 1))",
        ),
    ]),
    // The card's dynamic text colours vanish on the phone's blue outgoing bubble, so its text goes white.
    ("MentionAttachmentRenderer.swift", &[
        text("presentation[.]label as NSString", "presentation.displayLabel as NSString"),
        // UIKit text ignores the shim's bottom-left flip and draws mirrored; every element is centred, so top-left is identical.
        text("NSImage[(]size: size, flipped: false[)]", "NSImage(size: size, flipped: true)"),
    ]),
    ("NativeTimelineTextLayout.swift", &[
        text("[(]presentation[.]label as NSString[)][.]size", "(presentation.displayLabel as NSString).size"),
        text(
            r"(        private func resolvedTextBox\()",
            r"        private func lit(_ box: NativeTimelineAttributedTextBox) -> NativeTimelineAttributedTextBox {
            guard integratesWithBubble, NativeTimelineBubbleLayout.context(for: message, source: source).isOutgoing else { return box }
            let text = NSMutableAttributedString(attributedString: box.value)
            text.addAttribute(.foregroundColor, value: NSColor.white, range: NSRange(location: 0, length: text.length))
            return NativeTimelineAttributedTextBox(text, layoutHeightAdjustment: box.layoutHeightAdjustment)
        }

\g<1>",
        ),
        text(
            r"(?s)NativeTimelineEmbedLayout[.](resolvedTextBox|plainTextBox)\(((?:(?!\n        [}]).)*?\n            )\)",
            r"lit(NativeTimelineEmbedLayout.\g<1>(\g<2>))",
        ),
    ]),
    // A role colour is tinted onto its own chip, so light-mode text needs darkening to read.
    // The forwarded header's greys vanish on the phone's blue outgoing bubble.
    ("NativeTimelineRowPainterMessage.swift", &[
        text(
            r"usesGlass: settings[.]replyStyle == [.]glass,\n( +)glassShadow: settings[.]replyShadow,",
            r"usesGlass: settings.replyStyle == .glass || settings.replyStyle == .glassShadow,
\g<1>glassShadow: settings.replyStyle == .glassShadow,",
        ),
        text(
            r"usesGlass: \(input[.]model[?][.]interfaceSettings \?\? [.]defaults\)[.]replyStyle == [.]glass,\n( +)glassShadow: \(input[.]model[?][.]interfaceSettings \?\? [.]defaults\)[.]replyShadow",
            r"usesGlass: [.glass, .glassShadow].contains((input.model?.interfaceSettings ?? .defaults).replyStyle),
\g<1>glassShadow: (input.model?.interfaceSettings ?? .defaults).replyStyle == .glassShadow",
        ),
        // The reply line over a wallpaper was grey on grey: its preview takes nearly the full label colour and its
        // author's role colour is lifted toward white.
        text(
            r"foregroundColor\?[.]withAlphaComponent\(0[.]72\) \?\? [.]secondaryLabelColor",
            "foregroundColor?.withAlphaComponent(0.72) ?? NSColor.labelColor.withAlphaComponent(0.92)",
        ),
        text(
            r"[?] roleColor \?\? [.]labelColor : [.]labelColor\)",
            "? (roleColor?.blended(withFraction: 0.4, of: .white) ?? .labelColor) : .labelColor)",
        ),
        // Timestamps and day separators sit straight on the wallpaper, where secondary grey all but vanishes;
        // the label colour follows light and dark appearance, and the wallpaper's own tint keeps it legible.
        text(
            "(input[.]layout[.]timestampText[?][.]draw[(]in: frame, color: )[.]secondaryLabelColor",
            r"\g<1>NSColor.labelColor.withAlphaComponent(0.78)",
        ),
        text(
            r"(color: )[.]tertiaryLabelColor(,\n +alignment: [.]center,\n +lineBreakMode: [.]byClipping\n +[)]\n +[}]\n +if let pinnedAt)",
            r"\g<1>NSColor.labelColor.withAlphaComponent(0.7)\g<2>",
        ),
        text(
            "color: isUnread [?] MentionRed[.]nsColor : [.]secondaryLabelColor",
            "color: isUnread ? MentionRed.nsColor : NSColor.labelColor.withAlphaComponent(0.78)",
        ),
        // The glass reply bubble is real Liquid Glass: the canvas only reports where it sits (see PadReplyGlass).
        text(
            r"(?s)    private static func glassBubble[(]_ frame: CGRect, shadow: Bool[)] [{]\n.*?\n    [}]\n\n(    private static func referenceConnector)",
            r"    private static func glassBubble(_ frame: CGRect, shadow: Bool) {
        // A canvas cannot host live glass, so the timeline puts a real glass view under this frame instead.
        PadReplyGlass.record(frame)
    }

\g<1>",
        ),
        text(
            r"NSColor[.]tertiaryLabelColor[.]withAlphaComponent\(0[.]72\)[.]setFill\(\)",
            "(input.layout.bubbleRegion?.isOutgoing == true ? NSColor.white.withAlphaComponent(0.7) : NSColor.tertiaryLabelColor.withAlphaComponent(0.72)).setFill()",
        ),
        text(
            r#"(                "↗ Forwarded",\n                in: headerFrame,\n                font: italicFont,\n                color: )[.]secondaryLabelColor"#,
            r"\g<1>input.layout.bubbleRegion?.isOutgoing == true ? .white : .secondaryLabelColor",
        ),
        text(
            "color: input[.]isForwardedSourceHovered [?] [.]labelColor : [.]secondaryLabelColor",
            "color: input.layout.bubbleRegion?.isOutgoing == true ? .white : input.isForwardedSourceHovered ? .labelColor : .secondaryLabelColor",
        ),
    ]),
    ("NativeTimelineRowPainterText.swift", &[
        text(
            r"roleColor\(presentation[.]colorHex\) [?][?] [.]sakuraCordAccentColor",
            "roleColor(presentation.colorHex).map { UITraitCollection.current.userInterfaceStyle == .dark ? $0 : ($0.blended(withFraction: 0.45, of: .black) ?? $0) } ?? .sakuraCordAccentColor",
        ),
    ]),
    ("NativeTimelineCanvasPointerInput.swift", &[
        // A finger on a reaction toggles it on lift, not as it lands, so a hold can show who reacted instead (PadReactionPress).
        text(
            r"(        pointer[.]reactionMouseMonitor = NSEvent[.]addLocalMonitorForEvents[(]\n            matching: )[.]leftMouseDown\n",
            r"\g<1>UIDevice.current.userInterfaceIdiom == .phone ? [.leftMouseDown, .leftMouseDragged, .leftMouseUp] : .leftMouseDown
",
        ),
        text(
            r"(            else [{] return event [}]\n)(            let point = self[.]convert[(]event[.]locationInWindow, from: nil[)]\n            // An inline editor's suggestions)",
            r"\g<1>            if event.type != .leftMouseDown { return self.padReactionPress.follow(event, in: self) ? nil : event }
\g<2>",
        ),
        text(
            r"            self[.]activateReactionPointerHit[(]hit[)]\n            return nil\n",
            r"            if !self.padReactionPress.begin(hit, in: self) { self.activateReactionPointerHit(hit) }
            return nil
",
        ),
        text(
            "[}] else if attachment[.]mediaKind == [.]video [{]",
            "} else if attachment.mediaKind == .video, UIDevice.current.userInterfaceIdiom != .phone {",
        ),
        // An anchored popover is clipped by a phone's screen edges; the shared profile card replaces it.
        text(
            r"( *)(let requestID = model[.]showProfile[(]for: user, sourceMessage: sourceMessage[)]\n)",
            r"\g<1>model.padShowProfile(user, sourceMessage: sourceMessage); return
\g<0>",
        ),
        // A touch would leave a row's action capsule hovered over its text; a phone reaches those actions by long press.
        text(
            "!suppressesHoverPresentation && !WorkspaceLayoutMotion[.]isMoving",
            "!suppressesHoverPresentation && !WorkspaceLayoutMotion.isMoving && UIDevice.current.userInterfaceIdiom != .phone",
        ),
        text(
            r"(    override func mouseMoved\(with event: NSEvent\) [{]\n)",
            r"\g<1>        padGIFStar.pointerMoved(to: convert(event.locationInWindow, from: nil))
",
        ),
        text(
            r"(    override func mouseExited\(with event: NSEvent\) [{]\n)",
            r"\g<1>        padGIFStar.hide()
",
        ),
        // The swipe's pan cancels the touch, and the bridge delivers a cancel as a release that would open the attachment under the finger.
        text(
            r"(    override func mouseUp\(with event: NSEvent\) [{]\n)",
            r"\g<1>        if padSwipe.isSwiping { pressedActivationTarget = nil; textSelectionGesture = nil; return }
",
        ),
        // A finger's sideways drag is a reply swipe or the sidebar, which take it only after it has begun selecting text.
        text(
            r"guard let gesture = textSelectionGesture else [{]\n            super[.]mouseDragged",
            r"guard let gesture = textSelectionGesture, UIDevice.current.userInterfaceIdiom != .phone else {
            super.mouseDragged",
        ),
    ]),
    // The swiped message itself slides with the finger, so the reply plainly comes from that row.
    // Setting bounds on a UIView resizes its coordinate space without scaling what it holds, so the shrunk controls are transformed.
    ("NativeTimelineInlinePlayer.swift", &[
        text(
            r"( *)scaler[.]frame = bounds\n *scaler[.]bounds[.]size = (CGSize[(][^\n]*[)])\n",
            r"\g<1>scaler.transform = .identity
\g<1>scaler.bounds = CGRect(origin: .zero, size: \g<2>)
\g<1>scaler.center = CGPoint(x: bounds.midX, y: bounds.midY)
\g<1>scaler.transform = CGAffineTransform(scaleX: scale, y: scale)
",
        ),
    ]),
    ("NativeTimelineCanvasDrawing.swift", &[
        // Real glass under a reply bubble: each row reports where its bubbles sit as it is rasterised,
        // and the canvas reconciles the glass views after every paint.
        text(
            r#"(        AppPerformanceSignposts[.]measureSync\("TimelineRowRaster"\) [{]\n)"#,
            r"\g<1>            PadReplyGlass.begin()
",
        ),
        text(
            r"(        flippedGraphics[.]flushGraphics\(\)\n)",
            r"        PadReplyGlass.commit(item.identifier)
\g<1>",
        ),
        text(
            r"(            drawTimeline\(in: dirtyRect\)\n        [}]\n)",
            r"\g<1>        scheduleReplyGlass()
",
        ),
        // A row painted straight to the canvas while scrolling has no bitmap to rasterise, so it reports its bubbles
        // too; otherwise a changed layout keeps the glass at the row's old geometry until it is next rasterised.
        text(
            r#"(?s)(            AppPerformanceSignposts[.]measureSync\("TimelineLiveScrollDirectPaint"\) [{]\n)(.*?\n)(            [}]\n)"#,
            r"\g<1>                PadReplyGlass.begin()
\g<2>                PadReplyGlass.commit(item.identifier, originY: rowFrame.minY)
\g<3>",
        ),
        // A phone's layer past the GPU texture limit renders blank or in torn slices while scrolling, so the
        // timeline paints through a viewport-sized surface, as the member list does.
        text(
            r#"    override func draw\(_ dirtyRect: NSRect\) [{]\n        AppPerformanceSignposts[.]measureSync\(\"TimelineCanvasDraw\"\)"#,
            r#"    override func didMoveToWindow() {
        super.didMoveToWindow()
        viewportBacking.attach(to: self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        viewportBacking.reposition()
    }

    override func setNeedsDisplay() { viewportBacking.invalidate(nil) }
    override func setNeedsDisplay(_ rect: CGRect) { viewportBacking.invalidate(rect) }

    func drawTimelineCanvas(_ dirtyRect: NSRect) {
        AppPerformanceSignposts.measureSync("TimelineCanvasDraw")"#,
        ),
        // Moving the window keeps document coordinates, so the viewport surface's pixels stay valid and it
        // repaints only what newly scrolls in; invalidating it all would redraw every screen on the main thread.
        text(r"(self[.]bounds = bounds\n)(?: *//[^\n]*\n)* *needsDisplay = true\n", r"\g<1>"),
        text(
            r"(        for index in displayedRows [{]\n            let rowFrame = rowFrame\(at: index\)\n)",
            r"\g<1>            let padSwipeContext = NSGraphicsContext.current?.cgContext
            padSwipeContext?.saveGState()
            defer { padSwipeContext?.restoreGState() }
            if let padSwipeContext, case let padSwipeOffset = padSwipe.offset(forRow: index), padSwipeOffset != 0 {
                // The date and NEW dividers drawn atop a swiped message stay put; only the message slides.
                let padDividerMaxY = rowFrame.minY + max(layouts[index].daySeparatorFrame?.maxY ?? 0, layouts[index].unreadSeparatorFrame?.maxY ?? 0)
                if padDividerMaxY > rowFrame.minY {
                    padSwipeContext.saveGState()
                    padSwipeContext.clip(to: CGRect(x: rowFrame.minX, y: rowFrame.minY, width: rowFrame.width, height: padDividerMaxY - rowFrame.minY))
                    drawTimelineRow(at: index, rowFrame: rowFrame, dirtyRect: dirtyRect, visibleMediaKeys: visibleMediaKeys)
                    padSwipeContext.restoreGState()
                    padSwipeContext.clip(to: CGRect(x: rowFrame.minX, y: padDividerMaxY, width: rowFrame.width, height: rowFrame.maxY - padDividerMaxY))
                }
                padSwipeContext.translateBy(x: padSwipeOffset, y: 0)
            }
",
        ),
    ]),
    ("NativeTimelineCanvasView.swift", &[
        text(
            r"(    var actions: NativeTimelineRowActions[?]\n)",
            r"\g<1>    let padSwipe = PadTimelineSwipe()
    let padGIFStar = PadGIFFavoriteStar()
    let padReactionPress = PadReactionPress()
    lazy var viewportBacking: NSViewportBackingView = {
        let backing = NSViewportBackingView(frame: .zero)
        backing.drawContent = { [weak self] rect in self?.drawTimelineCanvas(rect) }
        backing.drawsAsynchronously = { MetalFeature.timeline.isEnabled }
        return backing
    }()
",
        ),
        text(
            r"(( *)super[.]init\(frame: frameRect\)\n)",
            r"\g<1>\g<2>padSwipe.attach(to: self)
\g<2>padGIFStar.attach(to: self)
\g<2>attachMessageEntities()
",
        ),
        text(
            "mediaViewerHost[.]translatesAutoresizingMaskIntoConstraints = false",
            "mediaViewerHost.translatesAutoresizingMaskIntoConstraints = true",
        ),
        text(r"\n *pressureConfiguration = NSPressureConfiguration\([^\n]*", ""),
    ]),
    // NSLayoutManager's storage is optional on both platforms, unlike UITextView's.
    ("ComposerLayoutManager.swift", &[
        text(r"\btextStorage\b", "textStorage__KEEP"),
    ]),
    ("ForumPostPreviewText.swift", &[
        text(
            r"let resolved = NSColor\(cgColor: color[.]cgColor\)",
            "let resolved = Optional(NSColor(cgColor: color.cgColor))",
        ),
    ]),
    ("ForumSearchField.swift", &[
        text(r"\bcontrol[.]stringValue = ", "(control as? NSTextField)?.stringValue = "),
    ]),
    ("DiscordLaunchIcon.swift", &[
        text(
            r"var transform = AffineTransform\(translationByX: frame[.]minX, byY: frame[.]minY\)\s*transform[.]scale\(scale\)",
            "let transform = CGAffineTransform(translationX: frame.minX, y: frame.minY).scaledBy(x: scale, y: scale)",
        ),
        text(r"shape[.]transform\(using: transform\)", "shape.apply(transform)"),
    ]),
    // UIKit's text tables use different edge names and cannot be subclassed to draw,
    // so code blocks and quotes take plain fills and borders in the document viewer.
    ("MarkdownDocumentLayout.swift", &[
        text(r"\btextStorage\b", "textStorage__KEEP"),
        text("[.]absoluteValueType", ".absolute"),
        text("[.]percentageValueType", ".percentage"),
        text("[.]fixedLayoutAlgorithm", ".fixed"),
        text(r", edge: [.](min|max)([XY])\)", r", rectEdge: .\g<1>\g<2>Edge)"),
        text(r", edge: edge\)", ", rectEdge: edge)"),
        text(r"\[NSRectEdge[.]min([XY]), [.]max([XY])\]", r"[CGRectEdge.min\g<1>Edge, .max\g<2>Edge]"),
        text(r"setBorderColor\([.]separatorColor, for: [.]minY\)", "setBorderColor(.separatorColor, rectEdge: .minYEdge)"),
        text(
            r"override func drawBackground\(\s*withFrame",
            r"func drawBackground(
        withFrame",
        ),
        // Drawing inline code chrome re-enters TextKit 1 mid-draw on iOS and crashed the
        // release notes that contain inline code, so UIKit draws it as a text background.
        text(
            r"(?s)    override func drawBackground\(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint\) [{].*?\n    [}]\n\n",
            "",
        ),
        text(
            r"(block[.]setWidth\(px\(8\) [+] 1, type: [.]absolute, for: [.]padding\))",
            r"\g<1>
        block.backgroundColor = NativeTimelineRowPainter.discordCodeBackgroundColor",
        ),
        text(
            r"(block[.]setWidth\(px\(16\), type: [.]absolute, for: [.]padding, rectEdge: [.]minXEdge\))",
            r"\g<1>
        block.setWidth(px(4), type: .absolute, for: .border, rectEdge: .minXEdge)
        block.setBorderColor(.tertiaryLabel, rectEdge: .minXEdge)",
        ),
    ]),
    ("MarkdownDocumentText.swift", &[
        text("textView[.]textStorage[.]flatMap", "Optional(textView.textStorage).flatMap"),
        text(r"textView[.]scroll\(NSPoint\(", "textView.enclosingScrollView?.scroll(to: NSPoint("),
        text(
            r"(        if isInlineCode [{] attributes\[[.]discordMarkdownInlineCode\] = true)",
            r"\g<1>; attributes[.backgroundColor] = NativeTimelineRowPainter.discordCodeBackgroundColor",
        ),
    ]),
    ("NativeTimelineCanvasLinkContextMenu.swift", &[
        text(r"\n *icon[.]size = NSSize\(width: 16, height: 16\)", ""),
    ]),
    // UIView already has `interactions`.
    ("ForumBoardPointerInput.swift", &[
        text(r"\binteractions\b", "boardInteractions"),
    ]),
    ("ForumBoardPresentation.swift", &[
        text(r"\binteractions\b", "boardInteractions"),
    ]),
    // macOS hangs these from the window's titlebar; iPadOS has none to reach, so the
    // same items sit over the window's top edge, on the toolbar's row.
    ("WorkspaceTitlebar.swift", &[
        // The actions' ViewThatFits measures as its widest row even when the narrow one shows, so the title reserved
        // room for buttons that were not there and sat against the leading controls instead of the screen's centre.
        // The title now reserves what the shown row actually takes.
        text(
            r"(nonisolated private final class IslandMeasurement: @unchecked Sendable [{]\n    var size = CGSize[.]zero\n)",
            r"\g<1>    var usedWidth: CGFloat = 0
",
        ),
        text(
            r"(        var size: CGSize [{] measurement[.]size [}]\n)",
            r"\g<1>        var usedWidth: CGFloat { measurement.usedWidth }
",
        ),
        text(
            r"        let ideal = content[.]sizeThatFits\([.]unspecified\)\n        guard ideal != measurement[.]size else [{] return [}]\n        measurement[.]size = ideal\n",
            r"        let ideal = content.sizeThatFits(.unspecified)
        let used = content.sizeThatFits(proposal).width
        guard ideal != measurement.size || used != measurement.usedWidth else { return }
        measurement.size = ideal
        measurement.usedWidth = used
",
        ),
        text(
            r"min\(views[.]actions[.]size[.]width, actionsLimit\) [*] \(1 - widening\)",
            "min(views.actions.usedWidth > 0 ? views.actions.usedWidth : views.actions.size.width, actionsLimit) * (1 - widening)",
        ),
        text(
            r"(    let showsSearch: Bool\n)",
            r"\g<1>    var drawerOffset: CGFloat = 0
    var drawerProgress: CGFloat = 0
    var coveredByMediaViewer = false
    var leadingBarItems = 1
",
        ),
        text(
            r"(        anchor[.]overlay[.]apply[(]groups, showsSearch: showsSearch, environment: context[.]environment[)]\n)",
            r"\g<1>        // While the phone's search field is open the items stay hidden: seen through its glass they read as a ghost of the field.
        // The media viewer hides the bar, but these items float above it, over the viewer's own buttons.
        let alpha: CGFloat = (UIDevice.current.userInterfaceIdiom == .phone && (PadToolbarSearch.shared.isExpanded || coveredByMediaViewer)) ? 0 : 1 - drawerProgress
        anchor.targetAlpha = alpha
        // The items ride the conversation card as the drawer is dragged, and settle in its spring.
        let transform = CGAffineTransform(translationX: drawerOffset, y: 0)
        // Dragging tracks the finger; the drawer's own spring settles the items, and a modal fades them.
        let isSpringing = context.transaction.animation != nil
        let isDragging = drawerProgress > 0 && drawerProgress < 1 && !isSpringing
        if isDragging { anchor.overlay.transform = transform; anchor.overlay.alpha = alpha } else if anchor.overlay.alpha != alpha || anchor.overlay.transform != transform {
            UIView.animate(withDuration: isSpringing ? 0.35 : (alpha == 0 ? 0.15 : 0.06), delay: 0, usingSpringWithDamping: isSpringing ? 0.85 : 1, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { anchor.overlay.transform = transform; anchor.overlay.alpha = alpha }
        }
        anchor.overlay.isUserInteractionEnabled = drawerProgress == 0 && alpha > 0
",
        ),
        // Windows place their own columns; one shared geometry would move every window's toolbar.
        text(r"\n *WorkspaceColumnsGeometry[.]shared[.]observe\(self\)", ""),
        text(
            r"static let shared = WorkspaceColumnsGeometry\(\)\n",
            r"private static let detached = WorkspaceColumnsGeometry()
    private static let byWindow = NSMapTable<NSWindow, WorkspaceColumnsGeometry>.weakToStrongObjects()

    static func forWindow(_ window: NSWindow?) -> WorkspaceColumnsGeometry {
        guard let window else { return detached }
        if let geometry = byWindow.object(forKey: window) { return geometry }
        let geometry = WorkspaceColumnsGeometry()
        byWindow.setObject(geometry, forKey: window)
        return geometry
    }
",
        ),
        text(
            r"let geometry = WorkspaceColumnsGeometry[.]shared\n",
            r"let geometry = WorkspaceColumnsGeometry.forWindow(window)
        geometry.observe(self)
",
        ),
        text("WorkspaceColumnsGeometry[.]shared", "WorkspaceColumnsGeometry.forWindow(window)"),
        // Items sit in the window's top safe area, and each is centered on the search field's line.
        text(
            r"(?m)^( *)host[.]sizingOptions = \[\]$",
            r"\g<0>
\g<1>host.safeAreaRegions = []
\g<1>host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]",
        ),
        text(
            r"(?m)^( *)container[.]addSubview\(host[.]view\)$",
            r"\g<0>
\g<1>host.view.frame = container.bounds",
        ),
        text(
            r"(?s)        let proposal = ProposedViewSize\(bounds[.]size\)\n.*?        let ideal = content[.]sizeThatFits\([.]unspecified\)\n",
            r"        let ideal = content.sizeThatFits(.unspecified)
        let proposal = ProposedViewSize(width: bounds.width, height: ideal.height)
        let minX = isTrailing ? bounds.maxX - content.sizeThatFits(proposal).width : bounds.minX
        content.place(at: CGPoint(x: minX, y: bounds.midY), anchor: .leading, proposal: proposal)
",
        ),
        // A phone's conversation always begins at the screen's leading edge; a frame measured mid-layout left its items squeezed together.
        text(
            r"\n( +)span = conversation\n",
            r"
\g<1>span = convert(CGPoint(x: bounds.minX, y: 0), to: nil).x ... max(conversation.upperBound, convert(CGPoint(x: bounds.minX, y: 0), to: nil).x)
",
        ),
        // A side chat can open while the drawer still holds the card aside, and the card settling moves no column to report again;
        // side columns are placed against the conversation, which carried the same offset, so their items keep to the screen.
        text(
            r"\n(        )for id in order [{]\n( +)guard let views = groups\[id\] else [{] continue [}]\n",
            r"
\g<1>let columnShift = UIDevice.current.userInterfaceIdiom == .phone
\g<1>    ? convert(CGPoint(x: bounds.minX, y: 0), to: nil).x - (geometry.conversation?.lowerBound ?? 0) : 0\g<0>",
        ),
        text(
            r"span = column[.]minX [.][.][.] column[.]maxX\n",
            r"span = column.minX + columnShift ... column.maxX + columnShift
",
        ),
        // A phone DM's call buttons and "»" need the room the title's reserve would take; the title truncates instead.
        // A phone centres the conversation's title on the screen, as far as the controls either side allow.
        text(
            r"(        let titleWidth = fills [?] filled [*] \(1 - widening\) [+] natural [*] widening : natural\n        setFrame\(of: views[.]title[.]container, CGRect\(\n            x: )inset,",
            r"\g<1>!fills
                ? min(max(inset, (views.title.container.superview?.convert(CGPoint(x: UIScreen.appBounds.midX, y: 0), from: nil).x ?? 0) - titleWidth / 2), width - actionsWidth - inset * 2 - titleWidth)
                : inset,",
        ),
        // A phone's pane is always full width: its title fills the room beside the actions, not the width it first had sliding in.
        text(
            r"let filled = isFullWidth [?] min\(available, views[.]paneTitleWidth [?][?] available\) : available\n",
            r"let filled = available
",
        ),
        text(
            r"let titleWidth = fills [?] filled [*] \(1 - widening\) [+] natural [*] widening : natural\n",
            r"let titleWidth = fills && UIDevice.current.userInterfaceIdiom != .phone ? filled * (1 - widening) + natural * widening : natural
",
        ),
        text(
            r"let actionsLimit = max\(0, width - inset [*] 3 - InterfaceScale[.]metric\(96\)\)",
            "let actionsLimit = max(0, width - inset * 3 - InterfaceScale.metric(60))",
        ),
        // A phone's pane reaches the screen's edge, where its actions keep the same inset as the search field.
        text(
            r"(            if !endsAtSearch [{] visibleMaxX = maxX [}] else [{] maxX = min\(maxX, bounds[.]maxX\) [}]\n)",
            r"\g<1>            if id != WorkspaceTitlebar.conversationID { maxX -= 8 }
",
        ),
        // A phone's pane covers the conversation entirely; its own title must not show through the pane's glass.
        text(
            r"let alpha = leavingPaneAlphas\[id\] \?\? 1\n",
            r#"let coveredByPane = UIDevice.current.userInterfaceIdiom == .phone && id == WorkspaceTitlebar.conversationID
                && geometry.columns.contains { $0.id.hasPrefix("side-") && !$0.isDeparting && $0.reveal > 0.5 }
            let alpha = leavingPaneAlphas[id] ?? (coveredByPane ? 0 : 1)
"#,
        ),
        // In a narrow workspace a side chat covers the conversation rather than narrowing it.
        text(
            r"visibleMaxX = min\(span[.]upperBound, fullWidth[?][.]minX [?][?] [.]infinity\)",
            r#"let padCover = PadLayout.isNarrow(span.upperBound - span.lowerBound)
                    ? geometry.columns.lazy.filter { $0.id.hasPrefix("side-") }.map { $0.minX + columnShift }.min() : nil
                visibleMaxX = min(span.upperBound, fullWidth?.minX ?? .infinity, padCover ?? .infinity)"#,
        ),
        text(
            r"(?s)private func fadeSearch\(_ alpha: CGFloat\) [{].*?\n    [}]\n",
            r"private func fadeSearch(_ alpha: CGFloat) {
        if PadToolbarSearch.shared.alpha != alpha { PadToolbarSearch.shared.alpha = alpha }
    }
",
        ),
        // UIHostingController's view is opaque by default; NSHostingController's is transparent.
        text(
            r"(?m)^( *)host[.]sizingOptions = \[\]$",
            r"\g<0>
\g<1>host.view.backgroundColor = .clear",
        ),
        // Deferred: adding the overlay while UIKit is still moving this view into the window throws a hierarchy exception.
        text(
            r"(?s)guard let titlebar = window[?][.]standardWindowButton\([.]closeButton\)[?][.]superview else [{].*?titlebar[.]addSubview\(overlay\)\n",
            r"DispatchQueue.main.async { [weak self] in self?.installOverlay() }
",
        ),
        text(
            r"(        let overlay = WorkspaceTitlebarView\(\)\n)",
            r"\g<1>
        /// Where the overlay's alpha is headed, for an overlay this view installs after the first update has run.
        var targetAlpha: CGFloat = 1

        func installOverlay() {
            guard let content = window?.contentView else {
                overlay.removeFromSuperview()
                return
            }
            // SwiftUI rebuilds this view on unrelated updates; a fresh overlay starts unseen and fades in only when shown,
            // instead of flashing through a hidden one's glass.
            if overlay.superview == nil {
                overlay.alpha = 0
                // The first update ran before this view had a window, so nothing else would fade the items in until the next update.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.overlay.alpha = self.targetAlpha }
                }
            }
            let host: UIView = window ?? content // not the root controller's view: subviews there detach it, which breaks pickers
            // Never a navigation controller's view: inserting there mid-transition throws a hierarchy exception.
            if let rootView = window?.rootViewController?.view, rootView.superview === host {
                // Directly above the app's own views: a picker or sheet, which UIKit adds to the window later, then draws over the items.
                let order = host.subviews
                if order.firstIndex(of: overlay) != (order.firstIndex(of: rootView) ?? -2) + 1 { host.insertSubview(overlay, aboveSubview: rootView) }
            } else if overlay.superview == nil {
                host.addSubview(overlay)
            }
            let frame = CGRect(x: 0, y: 0, width: host.bounds.width, height: UIWindow.ak_toolbarCenterY * 2)
            // The drawer slides the overlay by transform, under which `frame` is not the layout rectangle.
            if overlay.bounds.size != frame.size { overlay.bounds = CGRect(origin: .zero, size: frame.size) }
            let center = CGPoint(x: frame.midX, y: frame.midY)
            if overlay.center != center { overlay.center = center }
            overlay.autoresizingMask = [.width]
        }
",
        ),
        text(
            r"(        )anchor[.]overlay[.]apply\(",
            r"\g<1>anchor.installOverlay()
\g<1>anchor.overlay.leadingBarItems = leadingBarItems
\g<1>anchor.overlay.apply(",
        ),
        text(
            r"(?s)\n *// The toolbar re-hosts its search field, in fresh glass, whenever.*?for name in \[NSToolbar[^\n]*[{].*?\n        [}]\n",
            r"
",
        ),
        text(r"(?s)    @objc private func toolbarItemsDidChange\(.*?\n    [}]\n", ""),
        text(
            r"(?s)    /// Where the window's own leading controls end in this view.*?private var measuredLeadingControlsMaxX: CGFloat [{].*?\n    [}]\n",
            r"    /// The phone bar's leading buttons: the menu button, and in a thread its back button.
    var leadingBarItems = 1

    /// A thread's back button joins the menu button's glass, which widens by about 56 points.
    private var leadingControlsMaxX: CGFloat { 68 + CGFloat(leadingBarItems - 1) * 56 }
",
        ),
        text(
            r"(?s)private var searchItemView: NSView[?] [{].*?\n    [}]\n",
            r"private var searchItemView: NSView? { nil }
",
        ),
        text(
            r"(?s)private var searchFieldMinX: CGFloat[?] [{].*?\n    [}]\n",
            r"private var searchFieldMinX: CGFloat? {
        let metrics = PadToolbarSearch.shared.metrics
        // A phone's search field expands over the row rather than moving the items beside it, so they keep
        // the room of its collapsed circle, whose size and place are fixed, however far it has opened.
        if UIDevice.current.userInterfaceIdiom == .phone { return PadToolbarSearch.shared.isVisible ? bounds.maxX - 16 - 44 : nil }
        return PadToolbarSearch.shared.isVisible && metrics.isValid ? bounds.maxX - metrics.trailingInset - metrics.fieldWidth : nil
    }
",
        ),
        text("translatesAutoresizingMaskIntoConstraints = false", "translatesAutoresizingMaskIntoConstraints = true"),
        // UIKit presents only from a controller in its hierarchy, so the title's topic and member popovers showed nothing
        // until each island's host became a child of the window's root controller.
        text(
            r"(        func setContent\(_ content: AnyView\) [{])",
            r"        func adopt(by parent: UIViewController?) {
            guard host.parent !== parent else { return }
            host.removeFromParent()
            if let parent { parent.addChild(host); host.didMove(toParent: parent) }
        }

\g<1>",
        ),
        text(
            r"(        var paneTitleWidth: CGFloat[?]\n)",
            r"\g<1>        var islands: [Island] { [title, actions] + (fullWidthActions.map { [$0] } ?? []) }
",
        ),
        text(
            r"(                island[.]container[.]removeFromSuperview\(\)\n)",
            r"\g<1>                island.adopt(by: nil)
",
        ),
        text(
            r"(            views[.]clip[.]removeFromSuperview\(\)\n)",
            r"\g<1>            views.islands.forEach { $0.adopt(by: nil) }
",
        ),
        text(
            r"(        removeGroups [{] replaced[.]contains\(\$0\) [}]\n)",
            r"\g<1>        for views in self.groups.values { views.islands.forEach { $0.adopt(by: window?.rootViewController) } }
",
        ),
        // A host that is already a child while its view changes windows throws a hierarchy exception, since the items
        // sit beside the root controller's view rather than in it: unparent before the move and adopt after it.
        text(
            r"(        super[.]viewWillMove\(toWindow: newWindow\)\n)",
            r"        for views in groups.values { views.islands.forEach { $0.adopt(by: nil) } }
\g<1>    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for views in groups.values { views.islands.forEach { $0.adopt(by: window?.rootViewController) } }
",
        ),
    ]),
    // A phone dialog sits over the themed window, so it carries the theme rather than plain white.
    ("SakuraCordWelcomeSequence.swift", &[
        // Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        text("SakuraCordThemeStore[.]shared[.]activeTheme", "SakuraCordGradientTheme.defaultTheme"),
    ]),
    // The accent drives icons and tints, and the darkened text variant reads as near-black on a phone's light theme.
    ("ThemeServices.swift", &[
        // The background keeps the size it has without the keyboard, so the gradient stays put while the keyboard rises.
        text(
            r"(?s)(struct SakuraCordThemeBackground: View [{].*?    var body: some View [{]\n)(        if themeStore[.]usesSystemSurface [{].*?\n        [}]\n)(    [}]\n)",
            r"\g<1>        Group {
\g<2>        }
        .ignoresSafeArea(.keyboard)
\g<3>",
        ),
        // A chosen accent tints controls without touching the theme's gradient.
        text(
            r"(func accentNSColor\(\) -> NSColor [{]\n)",
            r"\g<1>        if let accent = PadAccentStore.shared.choice.uiColor { return accent }
",
        ),
        text(
            r"(            let source = SakuraCordThemeRGB\(\n                hue: accentColor[.]hue,\n                saturation: accentColor[.]saturation,\n                brightness: 0[.]82\n            \)\n)            return NSColor\(theme[.]readableForeground\(source, for: themeAppearance\)\)",
            r"\g<1>            return NSColor(source)",
        ),
    ]),
    // Glass drawn as a background view joins the panel's glass container and covers the panel's content.
    ("WindowModalPanel.swift", &[
        // The anchor only finds the window. On iOS it is a touch-taking view, and over the Tabs
        // channel list, which the full-height server switcher overlaps, it swallows scrolling.
        text(
            r"([.]environment\([\\][.]locale, locale\)\n +[}]\))(\n +[}]\n +[}]\n[}]\n\nprivate struct WindowModalPanelSurface)",
            "\\g<1>\n            .allowsHitTesting(false)\\g<2>",
        ),
        text(
            r"return background\(Color\(nsColor: [.]windowBackgroundColor\), in: shape\)",
            r"return background(Color.clear, in: shape)
            .glassEffect(.regular, in: shape)",
        ),
        // Moves the surface and its glass together; offsetting only a modal's content left its glass behind (#172).
        // The backdrop goes behind the padding so it still dims, and dismisses, behind the keyboard.
        text(
            r"\n *WindowModalBackdrop\(dismiss: [{] context\(\) [}]\)\n",
            r"
",
        ),
        text(
            r"\n( *)[.]focusable\(\)[.]focusEffectDisabled\(\)[.]accessibilityAddTraits\([.]isModal\)",
            r"
\g<1>.modifier(PadModalKeyboardAvoidance())
\g<1>.background { WindowModalBackdrop(dismiss: { context() }) }\g<0>",
        ),
        // A tall modal (Forward) filled the whole window, running under the header pills and over the composer; it keeps clear of both.
        text(
            r"(height: max\(0, geometry[.]size[.]height - InterfaceScale[.]metric\(48\) - \(title == nil [?] 0 : InterfaceScale[.]metric\(56\)\))\)",
            r"\g<1> - (2 * (PadSafeArea.top + 60)))",
        ),
    ]),
    ("WindowModalOverlay.swift", &[
        text(r"override func resize\(withOldSuperviewSize", "func resize(withOldSuperviewSize"),
    ]),
    // iPadOS has no static code API and no way to run a downloaded app.
    ("PRBuildRecovery.swift", &[
        text(r"(?s)\n *var code: SecStaticCode[?].*?signatureVerificationFailed\(validationStatus\)\n\s*[}]", ""),
    ]),
    ("WindowModalCoordinator.swift", &[
        // A hosting view can't take focus here, which would leave it with the composer.
        text(
            r"(?m)^( *)window[.]makeFirstResponder\(host\)$",
            r"\g<1>window.firstResponder?.resignFirstResponder()
\g<1>window.makeFirstResponder(host)",
        ),
        text(r"\(responder as[?] NSText\)[.]flatMap [{][^\n]*?[}] [?][?] ", ""),
    ]),
    // These views are placed by frame; UIKit would otherwise leave them to Auto Layout.
    // Three sticker tiles are wider than a phone-width picker.
    // A phone has no hardware keyboard to bind, so the shortcuts page is left out of the sidebar and search.
    // It stays in the catalog, which settings import and export look its title up in.
    ("SettingsCatalog+SoftwareUpdates.swift", &[
        // Search lists only what the iOS page has: the Mac's Sparkle, release-track and pull request controls
        // would open the page with nothing to point at. Their IDs stay defined for settings export and import.
        text(
            r"(?s)(static let softwareUpdatesControls: \[SettingsControlMetadata\] = \[\n).*?(\n    \]\n)",
            r#"\g<1>        control(
            .checkForUpdates,
            page: .softwareUpdates,
            section: .softwareUpdates,
            label: "Check for Updates",
            help: "Look for a newer SakuraCord release on GitHub.",
            keywords: ["update now", "new version", "release"],
            scope: .appWideLocal,
            persistence: .notApplicable,
            reset: .notApplicable
        ),\g<2>"#,
        ),
        text(
            r#"[.]softwareUpdates, group: [.]sakuraCord, title: "Updates","#,
            r#".softwareUpdates, group: .preferences, title: "Update and Sign","#,
        ),
        text(
            r#"help: "Manage signed SakuraCord update checks, downloads, and release tracks[.]",\n        keywords: \[[^\]]*\]"#,
            r#"help: "Update SakuraCord, re-sign it before it expires, and read release notes.",
        keywords: ["update", "release", "version", "changelog", "release notes", "sign", "re-sign", "signer", "Apple ID", "pairing file", "SideStore", "AltStore", "expire"]"#,
        ),
    ]),
    ("SettingsCatalog+Experiments.swift", &[
        // The phone's Experimental page holds the toggle, so search opens it there and the Mac's Experiments page is not listed.
        text("page: [.]experiments, section", "page: .experimental, section"),
        text(
            r##"([.]timelineGPUDrawing, page: )[.]experimental"##,
            r##"\g<1>.storageDownloads"##,
        ),
    ]),
    ("SettingsCatalog+Appearance.swift", &[
        text(
            r##"title: "Theme""##,
            r##"title: "Appearance""##,
        ),
        // A phone window has no opacity, so search would find a row that isn't there.
        text(
            r##"(?s)        control\(\n            [.]windowOpacity,.*?\n        \),\n"##,
            r##""##,
        ),
    ]),
    ("SettingsCatalog+Features.swift", &[
        text(
            r##"title: "Features", image: "square[.]stack[.]3d[.]up[.]fill""##,
            r##"title: "Chats & Messaging", image: "text.bubble.fill""##,
        ),
        text(
            r##"("channels", "hidden", "FakeNitro",)"##,
            r##""typing", "spelling", "startup", "launch", \g<1>"##,
        ),
    ]),
    ("SettingsCatalog+StorageDownloads.swift", &[
        text(
            r##"title: "Storage & Downloads""##,
            r##"title: "Performance & Storage""##,
        ),
        text(
            r##"("cache", "disk",)"##,
            r##""performance", "Metal", "GPU", \g<1>"##,
        ),
    ]),
    ("SettingsCatalog+General.swift", &[
        // Opening at login and confirming a quit are Mac behaviour: nothing on a phone reads them.
        text(
            r##"(?s)        control\(\n            [.]launchAtLogin,.*?\n        \),\n"##,
            r##""##,
        ),
        text(
            r##"(?s)        control\(\n            [.]confirmQuitActiveWork,.*?\n        \),\n"##,
            r##""##,
        ),
        // The rest of the General page is on Chats & Messaging.
        text(
            r##"page: [.]general,(\s+section)"##,
            r##"page: .features,\g<1>"##,
        ),
    ]),
    ("FeaturesSettingsPage.swift", &[
        text(
            r##"( +SettingsPageForm\(page: [.]features, state: state\) [{]\n)"##,
            r##"\g<1>            PadChatInputSections(model: model, state: state)
"##,
        ),
    ]),
    ("ContentSocialSettingsPage.swift", &[
        text(
            r##"( +SettingsPageForm\(page: [.]contentSocial, state: state\) [{]\n)"##,
            r##"\g<1>                PadListeningStatusSection()
"##,
        ),
    ]),
    ("VoiceVideoSettingsPage.swift", &[
        text(
            r##"( +SettingsPageForm\(page: [.]voiceVideo, state: state\) [{]\n)"##,
            r##"\g<1>            SpatialAudioSection()
"##,
        ),
    ]),
    ("StorageDownloadsSettingsPage.swift", &[
        text(
            r##"(\n            downloadsSection\n)"##,
            r##"\g<1>            MetalTimelineSection(state: state)
"##,
        ),
    ]),
    ("SettingsCatalog.swift", &[
        text(
            r"\n        experimentsPage,\n",
            r"
",
        ),
        // Update and Sign sits under General, above Appearance (the interface page), rather than near the end.
        text(
            r"\n        softwareUpdatesPage,\n",
            r"
",
        ),
        text(
            r"(\n        generalPage,\n)",
            r"\g<1>        softwareUpdatesPage,
",
        ),
        text(
            "pages[.]filter [{] [$]0[.]group == group [}]",
            "pages.filter { $0.group == group && $0.id != .keyboardShortcuts && $0.id != .general }",
        ),
        text(
            r"(\n    case about\n)",
            r"
    case liveActivities
    case appIntents
    case experimental\g<1>",
        ),
        text(
            r"(\n        voiceVideoPage,\n)",
            r#"\g<1>        page(
            .liveActivities, group: .preferences, title: "Live Activities", image: "platter.filled.bottom.iphone",
            help: "Choose which calls and server events show on the Lock Screen and in the Dynamic Island.",
            keywords: ["Dynamic Island", "Lock Screen", "calls", "events", "scheduled events", "priority"]
        ),
        page(
            .appIntents, group: .preferences, title: "App Intents", image: "app.connected.to.app.below.fill",
            help: "Choose what Siri, Spotlight and Shortcuts can do with your account: read, send, call, join servers and more.",
            keywords: ["Siri", "Shortcuts", "Spotlight", "Apple Intelligence", "voice", "automation", "permissions"]
        ),
        page(
            .experimental, group: .preferences, title: "Experimental", image: "flask.fill",
            help: "Try features that are still in beta, such as Rust networking, Focus Sync and stacked typing avatars.",
            keywords: ["Rust", "networking", "beta", "network stack", "experimental", "labs", "Focus", "Do Not Disturb", "status", "typing", "typing indicator", "avatars"]
        ),
"#,
        ),
        text(
            r##"(controls: SettingsCatalog[.]foundationControls)\n"##,
            r##"\g<1> + SettingsCatalog.padControls
"##,
        ),
    ]),
    ("DirectMessageInboxView.swift", &[
        text(
            r"(        List\(selection: [$]selection\) [{]\n)",
            r"\g<1>            PadFriendActivityRow(model: model)
",
        ),
        text(
            r"(\n( +)[.]tag\(DirectMessageSidebarSelection[.](?:friends|messageRequests)\)\n +[.]pointerStyle\([.]link\)\n)",
            r"\g<1>\g<2>.listRowBackground(Color.clear)
",
        ),
        // The special rows mark selection by weight and colour alone; the capsule is for channels.
        text(
            r"(        [.]mentionBadgeMotion\(count\)\n)",
            r"\g<1>        .padSelectedRow(false)
",
        ),
        text(r#"([}] header: [{]\n\s+Text\(\"Direct Messages\"\))"#, r"\g<1>.padSectionHeaderPill()"),
        text(
            r"(                    [.]tag\(DirectMessageSidebarSelection[.]channel\(channel[.]id\)\)\n                    [.]pointerStyle\([.]link\)\n)",
            r"\g<1>                    .listRowBackground(Color.clear)
                    .padSelectedRow(false)
",
        ),
        text(
            r"(        [.]padding\([.]top, ChatChromeMetrics[.]channelListTopPadding\)\n        )[.]clipped\(\)",
            r"\g<1>.padSidebarContentClip(Rectangle())",
        ),
        text(
            r"(        [.]padSidebarContentClip\(Rectangle\(\)\)\n)",
            r"\g<1>        .padListEdgeBlur(bottom: bottomContentInset)
",
        ),
        text("[.]listStyle[(][.]sidebar[)]", ".padSidebarListStyle()"),
    ]),
    ("SettingsViewState.swift", &[
        text(
            r"(        [}]\n)        return entries\n",
            r"\g<1>        return entries.filter { ![SettingsPageID.keyboardShortcuts, .general].contains($0.result.destination.page) }
",
        ),
    ]),
    // Fixed popover widths wider than a phone clip their content at the screen edge.
    ("WorkspaceNavigationOverlay.swift", &[
        // On a phone the switcher sits near the top, above the keyboard, and springs down out of it.
        text(
            r"( *)QuickSwitcherView\(model: model, animationState: animationState\)\n",
            r"\g<1>if UIDevice.current.userInterfaceIdiom == .phone {
\g<1>    QuickSwitcherView(model: model, animationState: animationState)
\g<1>        .scaleEffect(animationState.isVisible ? 1 : 0.9, anchor: .top)
\g<1>        .offset(y: animationState.isVisible ? 0 : -24)
\g<1>        .opacity(animationState.isVisible ? 1 : 0)
\g<1>        .blur(radius: animationState.isVisible ? 0 : 8)
\g<1>        .animation(.spring(duration: 0.35, bounce: 0.2), value: animationState.isVisible)
\g<1>        .padding(.top, PadSafeArea.top + 8)
\g<1>        .modifier(PadAboveKeyboard())
\g<1>} else {
\g<1>    QuickSwitcherView(model: model, animationState: animationState)
\g<1>}
",
        ),
        // A fixed height can't shrink, leaving the lower results under the keyboard on a shorter phone.
        text(
            r"frame\(width: InterfaceScale[.]metric\(570\), height: InterfaceScale[.]metric\(460\)\)",
            "frame(width: min(InterfaceScale.metric(570), UIScreen.appBounds.width - 24))\n            .frame(maxHeight: InterfaceScale.metric(460))",
        ),
    ]),
    ("MessagePeoplePopover.swift", &[
        text(
            r"CGSize\(width: InterfaceScale[.]metric\(540\)",
            "CGSize(width: min(InterfaceScale.metric(540), UIScreen.appBounds.width - 24)",
        ),
        // A sidebar wider than the people column beside it, like a poll's answers on a phone, sits above
        // them instead; a reaction's narrow emoji sidebar stays beside them at every Interface size (#172).
        text(
            r"(\n    var sidebarWidth: CGFloat = 220\n)",
            r"\g<1>    private var stacksSidebar: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && InterfaceScale.metric(sidebarWidth) * 2 > MessagePeoplePopoverLayout.size.width
    }
",
        ),
        text(
            r"( *)HStack\(spacing: 0\) [{]\n( *ScrollView\(\.vertical\) [{])",
            r"\g<1>(stacksSidebar ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))) {
\g<2>",
        ),
        text(
            r"[.]frame\(width: InterfaceScale[.]metric\(sidebarWidth\)\)",
            ".frame(width: stacksSidebar ? nil : InterfaceScale.metric(sidebarWidth), height: stacksSidebar ? InterfaceScale.metric(130) : nil)",
        ),
    ]),
    // The keyboard that search focus raises takes most of a phone, leaving the list a few rows beside the note and buttons.
    ("ForwardMessageOverlay.swift", &[
        text(
            r"            await Task[.]yield[(][)]\n            focus = [.]search\n",
            r"            await Task.yield()
",
        ),
    ]),
    ("ForwardDestinationModels.swift", &[
        // Fixed widths from the Mac overflow a phone-width screen.
        text(
            r"static var width: CGFloat [{] InterfaceScale[.]metric\(480\) [}]",
            "static var width: CGFloat { min(InterfaceScale.metric(480), UIScreen.appBounds.width - 24) }",
        ),
    ]),
    ("MessageSearchPanelView.swift", &[
        text(
            r"[.]background\(\n +Color\(nsColor: [.]windowBackgroundColor\),\n +in: (ConcentricRectangle\(cornerRadius: InterfaceScale[.]metric\(16\), style: [.]continuous\))\n +\)",
            r".background { SakuraCordThemeBackground().clipShape(\g<1>) }",
        ),
        // Fixed widths from the Mac overflow a phone-width screen.
        text(
            r"contentWidth: CGFloat [{] InterfaceScale[.]metric\(464\) [}]",
            "contentWidth: CGFloat { min(InterfaceScale.metric(464), UIScreen.appBounds.width - 24) }",
        ),
        // The page controls float over the results as a glass pill; the Mac's opaque bar cut the last message off in a hard line.
        text(
            r"\n            MessageSearchPagination\(model: model, search: search\)",
            r"
            .overlay(alignment: .bottom) { MessageSearchPagination(model: model, search: search) }",
        ),
        text(
            r"bottomContentInset: 0,",
            "bottomContentInset: PadSafeArea.bottom + ((search.page?.totalResults ?? 0) > MessageSearchQuery.pageSize ? InterfaceScale.metric(46) : 0),",
        ),
        text(
            r"( +)[.]scrollEdgeEffectStyle\([.]soft, for: [.]top\)\n",
            r"\g<0>\g<1>.ignoresSafeArea(.container, edges: .bottom)
",
        ),
        text(r"ControlGroup [{]", "HStack(spacing: 0) {"),
        text(
            r#"systemImage: "chevron[.](?:left|right)"\)\n +[.]labelStyle\([.]iconOnly\)"#,
            r"\g<0>
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)",
        ),
        text(
            r"[.]controlSize\([.]regular\)",
            r".buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())",
        ),
        text(r"\n +[.]background\([.]bar\)", ""),
    ]),
    // On a phone the results cover the conversation, so a jump landed out of sight; backing out through
    // the sidebar then reopened the channel at its newest messages instead of the result (#175).
    ("AppModelWorkspaceNavigation.swift", &[
        text(
            r"(            isKnownThread: isGuildThreadResult,\n            fullWidthThread: true\n        \)\n)",
            r"\g<1>        if UIDevice.current.userInterfaceIdiom == .phone { dismissMessageSearch() }
",
        ),
    ]),
    ("AccountSwitcherView.swift", &[
        // On a phone the card takes the sheet's width and sits under the close button, instead of floating in a sea of padding.
        text(
            r"[.]padding[(][.]horizontal, InterfaceScale[.]metric\(34\)\)\n( +)[.]padding[(][.]vertical, InterfaceScale[.]metric\(72\)\)\n +[.]frame[(]maxWidth: [.]infinity, minHeight: geometry[.]size[.]height[)]",
            r".padding(.horizontal, 12)
\g<1>.padding(.vertical, 72)
\g<1>.frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)",
        ),
        // The current account has no button, and its reserved width left the name no room on a phone.
        text(
            r"(            [}] else if isActive [{]\n)                Color[.]clear\n                    [.]frame\(width: InterfaceScale[.]metric\(78\), height: 1\)\n                    [.]accessibilityHidden\(true\)\n",
            r"\g<1>                EmptyView()
",
        ),
        // Fixed widths from the Mac overflow a phone-width screen.
        text(
            r"frame\(minWidth: InterfaceScale[.]metric\(860\), minHeight: InterfaceScale[.]metric\(600\)\)",
            "frame(minWidth: min(InterfaceScale.metric(860), UIScreen.appBounds.width - 24), minHeight: min(InterfaceScale.metric(600), UIScreen.appBounds.height))",
        ),
    ]),
    ("MediaViewerAudio.swift", &[
        // Fixed widths from the Mac overflow a phone-width screen.
        text(
            r"frame\(width: InterfaceScale[.]metric\(540\)\)",
            "frame(width: min(InterfaceScale.metric(540), UIScreen.appBounds.width - 24))",
        ),
    ]),
    ("VoiceAudioSettingsSection.swift", &[
        // Fixed widths from the Mac overflow a phone-width screen; the meter takes the row's width and the test button sits under it.
        text(
            r"frame\(width: InterfaceScale[.]metric\(520\), height: InterfaceScale[.]metric\(16\)\)",
            "frame(maxWidth: .infinity).frame(height: InterfaceScale.metric(16))",
        ),
        text(
            r"        HStack\(spacing: InterfaceScale[.]metric\(12\)\) [{]\n            VoiceMicrophoneLevelMeter\(tests: tests\)\n            Spacer\(minLength: InterfaceScale[.]metric\(12\)\)\n",
            r"        VStack(alignment: .leading, spacing: InterfaceScale.metric(12)) {
            VoiceMicrophoneLevelMeter(tests: tests)
",
        ),
        // LabeledContent stacks the slider and its percentage unevenly on a phone; the title and value share a line above the slider.
        text(
            r"        LabeledContent [{]\n            Slider\(value: [$]volume, in: 0 [.][.][.] 2\) [{]\n                Text\(title, bundle: #bundle\)\n            [}]\n            [.]labelsHidden\(\)\n            [.]tint\(SakuraCordAccentColor[.]color\)\n            Text\(volume, format: [.]percent[.]precision\([.]fractionLength\(0\)\)\)\n                [.]monospacedDigit\(\)\n                [.]foregroundStyle\([.]secondary\)\n                [.]frame\(width: InterfaceScale[.]metric\(46\), alignment: [.]trailing\)\n        [}] label: [{]\n            Text\(title, bundle: #bundle\)\n        [}]\n",
            r"        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title, bundle: #bundle)
                Spacer()
                Text(volume, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: $volume, in: 0 ... 2) {
                Text(title, bundle: #bundle)
            }
            .labelsHidden()
            .tint(SakuraCordAccentColor.color)
        }
",
        ),
    ]),
    ("ProfileNameStylePicker.swift", &[
        // Fixed widths from the Mac overflow a phone-width screen.
        text(
            r"CGSize\(width: InterfaceScale[.]metric\(380\)",
            "CGSize(width: min(InterfaceScale.metric(380), UIScreen.appBounds.width - 24)",
        ),
    ]),
    ("SkeletonShimmer.swift", &[
        // Every placeholder shape masks its own sweeping layer; on a phone those offscreen passes over the glass stutter.
        text(
            r"content[.]environment\(\\[.]skeletonShimmerEnabled, !reduceMotion\)",
            r"content.environment(\.skeletonShimmerEnabled, false)",
        ),
    ]),
    ("ExpandedProfileView.swift", &[
        // A phone's profile card already shows the profile; expanding it opens the widget board it can't fit beside it.
        text(
            r"(            [}] else [{]\n)(                expandedContent\n            [}])",
            r"            } else if UIDevice.current.userInterfaceIdiom == .phone {
                phoneWidgets
\g<1>\g<2>",
        ),
        text(
            r"(    @ViewBuilder\n    private var widgetBoard: some View [{])",
            r#"    private var phoneWidgets: some View {
        widgetBoard
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                HoverCloseButton(help: "Close Profile", accessibilityIdentifier: "expanded-profile-close") { modal?() }
                    .padding(InterfaceScale.metric(10))
            }
            .environment(\.profileCosmeticPolicy, model.cosmeticPolicy)
            .windowModalSize(width: 820, height: 720)
            .windowModal(item: $selectedGame) { game in
                ProfileGameView(model: model, game: game)
            }
    }

\g<1>"#,
        ),
    ]),
    // containerShape needs a RoundedRectangle; __KEEP stops the global concentric rule.
    // Inside a padded card, concentric corners shrink by the padding to nothing, which squared the answer rows.
    ("OnboardingQuestion.swift", &[
        text(r"RoundedRectangle\(cornerRadius: ", "RoundedRectangle__KEEP(cornerRadius: "),
    ]),
    ("GuildCustomizationView.swift", &[
        text(r"(let shape = )RoundedRectangle\(cornerRadius: ", r"\g<1>RoundedRectangle__KEEP(cornerRadius: "),
    ]),
    ("InboxPopoverView.swift", &[
        text(
            r"InboxEventDetailsView\(event: event, model: model\)",
            r"\g<0>.presentationBackground { SakuraCordThemeBackground() }",
        ),
        // A large segmented control overfills a phone-width popover.
        text(
            r"(        [.]pickerStyle\()[.]tabs\)\n        [.]controlSize\([.]large\)",
            r"\g<1>.segmented)
        .controlSize(.regular)
        .glassEffect(.regular.interactive(), in: Capsule())",
        ),
        // A phone shows mentions as swipeable cards; Unread keeps the timeline for its events, forums and group headers.
        text(
            r"(        [}] else [{]\n)(            NativeMessageTimelineView\(\n                model: model, conversation: [.]inbox)",
            r"        } else if inbox.tab == .mentions, UIDevice.current.userInterfaceIdiom == .phone {
            PadInboxMentionCards(model: model)
\g<1>\g<2>",
        ),
        text(
            r#"                systemImage: inbox[.]tab == [.]mentions [?] \"at\" : \"tray\",\n                description: nil"#,
            r#"                systemImage: inbox.tab == .mentions ? "at" : "checkmark.circle",
                description: Text(inbox.tab == .mentions ? "When someone mentions you, it shows up here." : "New messages in your servers and DMs show up here.")"#,
        ),
        text(
            r"frame\(width: InterfaceScale[.]metric\(460\)",
            "frame(width: padFillsSpace ? nil : min(InterfaceScale.metric(460), UIScreen.appBounds.width - 24)",
        ),
        text(
            r"height: InterfaceScale[.]metric\(580\)",
            "height: padFillsSpace ? nil : InterfaceScale.metric(580)",
        ),
        text(
            r"(struct InboxPopoverView: View \{\n    let model: AppModel\n)",
            "\\g<1>    /// The Notifications tab fills its page instead of taking the popover's size.\n    var padFillsSpace = false\n",
        ),
    ]),
    ("PinnedMessagesPopoverView.swift", &[
        text(
            r"frame\(width: InterfaceScale[.]metric\(440\)",
            "frame(width: min(InterfaceScale.metric(440), UIScreen.appBounds.width - 24)",
        ),
    ]),
    ("ThreadBrowserPopoverView.swift", &[
        // On a phone it fills its sheet; a fixed height taller than the sheet pushes the search header off the top.
        text(
            r"frame\(width: InterfaceScale[.]metric\(440\), height: InterfaceScale[.]metric\(560\)\)",
            "frame(width: nil, height: nil)",
        ),
        // A touch keyboard covers half the list, so search waits for a tap instead of opening it.
        text(
            r"(        [.]task [{]\n            await Task[.]yield\(\)\n            )isSearchFocused = true",
            r"\g<1>isSearchFocused = UIDevice.current.userInterfaceIdiom != .phone",
        ),
    ]),
    ("InboxScheduledEventView.swift", &[
        // A phone's own version is in PadEventDetails.swift.
        text(r"(?s)struct InboxEventDetailsView: View [{]\n.*?\n[}]\n\n", ""),
    ]),
    // The horizontal day strip would otherwise size the modal to every day; the time row and its buttons are sized for a Mac.
    ("ScheduleMessageView.swift", &[
        text(
            r"([.]padding\(InterfaceScale[.]metric\(24\)\)\n)(        [.]task [{] await perform [{] messages)",
            r"\g<1>        .frame(width: min(InterfaceScale.metric(440), UIScreen.appBounds.width - 24))
\g<2>",
        ),
        text(r"size: InterfaceScale[.]metric\(56\)", "size: InterfaceScale.metric(44)"),
        text(
            r"width: InterfaceScale[.]metric\(64\), height: InterfaceScale[.]metric\(64\)",
            "width: InterfaceScale.metric(52), height: InterfaceScale.metric(52)",
        ),
    ]),
    ("EditMessageView.swift", &[
        text(
            r"frame\(width: InterfaceScale[.]metric\(480\)",
            "frame(width: min(InterfaceScale.metric(480), UIScreen.appBounds.width - 24)",
        ),
    ]),
    ("StickerPickerView.swift", &[
        // On a phone the picker fills its bottom sheet instead of sitting in a fixed-size popover.
        text(
            r"[.]frame\(width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric\(420\)\)",
            ".frame(maxWidth: .infinity, maxHeight: .infinity)",
        ),
        text(
            "static let columns = 3",
            "static var columns: Int { max(2, min(3, Int((ChatChromeMetrics.emojiPickerWidth - 70) / 148))) }",
        ),
    ]),
    ("ChannelSidebarView.swift", &[
        // The profile card empties as the old account is torn down, so it closes before the switch starts.
        text(
            r"(                    switchAccount: [{] accountID in\n)                        (await model[.]switchAccount)",
            r"\g<1>                        isYouPopoverPresented = false
                        try? await Task.sleep(for: .milliseconds(450))
                        return \g<2>",
        ),
        // A server's banner tops its channel list, as in Discord's own phone app.
        text(
            r"(    let guildID: GuildID[?]\n)(    var customizationTitle: String = )",
            r"\g<1>    let bannerURL: URL?
\g<2>",
        ),
        text(
            r"(                            guildID: guild[?][.]id,\n)(                            customizationTitle: )",
            r"\g<1>                            bannerURL: PadNavigationLayout.isTabs ? nil : guild?.bannerURL,
\g<2>",
        ),
        text(
            r"(        List[(]selection: [$]selection[)] [{]\n)",
            r"\g<1>            if let bannerURL = input.bannerURL {
                // Runs up under the bar to the screen's top edge and fades into the list; the image only fills
                // the frame, so a banner of any shape cannot widen its row.
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .padding(.top, PadSafeArea.top)
                    .frame(maxWidth: .infinity)
                    .background(alignment: .top) { AsyncImage(url: bannerURL) { $0.resizable().scaledToFill() } placeholder: { Color.primary.opacity(0.04) } }
                    // A scrim under the status bar keeps the clock and battery readable over a bright banner.
                    .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: PadSafeArea.top + 24) }
                    .clipped()
                    // Both edges fade, so the banner blends into the theme even when the list sits it lower than the screen's top.
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    // Pulling the list past its top zooms the banner up from its bottom edge into the gap, as Discord does,
                    // and only sideways is it held to its row, so it grows over the empty top but not over the rail.
                    .visualEffect { content, proxy in
                        content.scaleEffect(1 + max(0, proxy.frame(in: .scrollView).minY) / max(proxy.size.height, 1), anchor: .bottom)
                    }
                    .mask(alignment: .bottom) { Rectangle().padding(.top, -UIScreen.appBounds.height) }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
                    .accessibilityHidden(true)
            }
",
        ),
        // A phone's category pill spans the sidebar, so its chevron sits at the trailing edge instead of leaving the pill empty.
        text(
            r#"(                            Text\(name\)\n)(                            Image\(systemName: isExpanded \? \"chevron[.]down\" : \"chevron[.]right\"\)\n.*?\n.*?\n)                            Spacer\(minLength: 0\)\n"#,
            r"\g<1>                            Spacer(minLength: 0)
\g<2>",
        ),
        // The card must keep its profile until it has slid away, or it collapses the moment it starts closing.
        text(
            r"(            guard !isPresented, let profileRequestID else [{] return [}]\n)            model[.]dismissContextualProfile[(]requestID: profileRequestID[)]\n            self[.]profileRequestID = nil\n",
            r"\g<1>            Task {
                try? await Task.sleep(for: .milliseconds(450))
                guard !isYouPopoverPresented, self.profileRequestID == profileRequestID else { return }
                model.dismissContextualProfile(requestID: profileRequestID)
                self.profileRequestID = nil
            }
",
        ),
        // The drawer covers the call's channel, so opening it from the voice panel also slides the drawer away.
        text(
            r"(                        voiceModel[.]navigate[(]to: channelID[)]\n)",
            r"\g<1>                        PadNavigationStyle.open(voiceModel, showing: channelID) { withAnimation(PadNavigationStyle.drawerAnimation) { PadLayout.forModel(voiceModel).drawerIsOpen = false } }
",
        ),
        // The list's own divider and row padding would cut the thread branch between two threads of one channel.
        text(
            r"( *)([.]tag\(GuildSidebarSelection[.]thread\(row[.]id\)\))\n",
            r"\g<1>\g<2>
\g<1>.listRowSeparator(.hidden)
\g<1>.listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 20))
",
        ),
        // Switching between Messages and a server swaps the whole list, so it crossfades rather than cutting.
        text(
            r"(            [.]zIndex\(1\)\n        [}]\n)(        [.]font\([.]interfaceSystem\(size: InterfaceTypographyMetrics[.]interfaceTextSize\)\))",
            r"\g<1>        .animation(.easeInOut(duration: 0.22), value: guild == nil)
\g<2>",
        ),
        // A phone's glass category pills already set the page rows apart, so the divider only draws a stray line.
        text(
            r"(            if )(input[.]hasGuide \|\| input[.]hasCustomization \{\n                Divider\(\))",
            r"\g<1>UIDevice.current.userInterfaceIdiom != .phone, \g<2>",
        ),
        // Page rows and their divider take the sidebar's themed background, as the channel rows do, instead of the list's white.
        text(
            r"(        [.]tag\(GuildSidebarSelection[.]page\(page\)\)\n)",
            r"\g<1>        .padding(.horizontal, 16)
        .listRowBackground(Color.clear)
",
        ),
        text(
            r"(                    [.]listRowInsets\(EdgeInsets\(\)\)\n)(                    [.]selectionDisabled\(\)\n)",
            r"\g<1>                    .listRowBackground(Color.clear)
\g<2>",
        ),
        // The list reports no change for the row already selected, so picking the channel a server switch restored closes the drawer here.
        text(
            r"(        [.]mentionBadgeMotion\(channel[.]mentionCount\)\n)",
            r"\g<1>        .padSelectedRow(isSelected)
        .simultaneousGesture(TapGesture().onEnded { withAnimation(PadNavigationStyle.drawerAnimation) { PadLayout.forModel(model).drawerIsOpen = false } }, isEnabled: isSelected)
",
        ),
        text(
            r"        [.]clipShape\(SidebarContentClip\(",
            r"        .padSidebarUnderBar()
        .padSidebarContentClip(SidebarContentClip(",
        ),
        text(
            r"[.]padding\([.]top, ChatChromeMetrics[.]channelListTopPadding\)\n        [.]clipped\(\)",
            // Tabs stands the server's header right above the list, which needs no gap of its own.
            ".padding(.top, PadNavigationLayout.isTabs ? 0 : ChatChromeMetrics.channelListTopPadding)
        .padSidebarContentClip(Rectangle())",
        ),
        text(
            r"[.]stableMemberProfilePopover\(isPresented: [$]isYouPopoverPresented\)",
            ".padProfileSheet(isPresented: $isYouPopoverPresented, frame: model.padProfileFrame(model.liveProfilePresentation(for: .contextual)))",
        ),
        // The phone sidebar fills the screen, so the macOS content card's outline only draws a stray frame.
        text(
            r"(            [.]stroke\()Color\(nsColor: [.]separatorColor\)(, lineWidth: separatorLineWidth\))",
            r"\g<1>Color.clear\g<2>",
        ),
        // The phone's account panel sits on its own glass, so spacing sets it apart from the channels without a line.
        text(
            r"(        VStack\(spacing: InterfaceScale[.]metric\(4\)\) [{]\n)(            Divider\(\)\n                [.]padding\([.]horizontal, InterfaceScale[.]metric\(8\)\)\n                [.]padding\([.]bottom, InterfaceScale[.]metric\(4\)\)\n)",
            r"\g<1>            if UIDevice.current.userInterfaceIdiom != .phone {
\g<2>            }
",
        ),
        // The first category under the server's page rows isn't a list Section, so it takes the same pill itself.
        text(
            r"(            [}] else if followsPageDestinations [{]\n                categoryHeader\n                    [.]font\([.]interface\([.]subheadline\)[.]weight\([.]semibold\)\))",
            r"\g<1>
                    .padSectionHeaderPill()",
        ),
        text(
            r"(Section [{] channelRows [}] header: [{]\n\s+categoryHeader\n\s+[.]interfaceFontOverride\([.]interface\([.]subheadline\)[.]weight\([.]bold\)\))",
            r"\g<1>
                        .padSectionHeaderPill()",
        ),
        // A phone's plain list paints opaque rows over the theme; macOS's sidebar rows are clear.
        text(
            r"(                    [)] [?][?] false\n                [)])\n(            [}]\n\n        [}]\n        [.]listStyle\([.]sidebar\))",
            r"\g<1>
                .listRowBackground(Color.clear)
\g<2>",
        ),
        text("[.]listStyle[(][.]sidebar[)]", ".padSidebarListStyle(hasBanner: input.bannerURL != nil)"),
        // The Direct Messages list would open its remembered conversation as it appears on a phone, so it shows none selected until one is tapped.
        text(
            r"(    @State private var accountControlHeight: CGFloat = 0\n)",
            r"\g<1>    @State private var hasChosenDirectMessage = UIDevice.current.userInterfaceIdiom != .phone
",
        ),
        text(
            r"(                    selection: directMessageSelection,\n                    bottomContentInset: accountControlHeight\n                [)]\n)",
            r"\g<1>                .onAppear { hasChosenDirectMessage = false }
",
        ),
        // The Invite button floats over the end of the Messages list, just above the account panel.
        text(
            r"(                    selection: directMessageSelection,\n                    bottomContentInset: accountControlHeight)",
            r"\g<1> + PadInviteMenu.reservedHeight",
        ),
        text(
            r"(                accountControlHeight = height\n)",
            r"\g<1>                PadLayout.forModel(voiceModel).accountControlHeight = height
",
        ),
        text(
            r"(    private var directMessageSelection: Binding<DirectMessageSidebarSelection[?]> [{]\n        Binding[(]\n            get: [{]\n)",
            r"\g<1>                guard hasChosenDirectMessage else { return nil }
",
        ),
        text(
            r"(            set: [{] newSelection in\n)(                switch newSelection [{]\n                case [.]friends:)",
            r"\g<1>                if newSelection != nil { hasChosenDirectMessage = true }
                if let newSelection, newSelection == .friends || newSelection == .messageRequests || newSelection == voiceModel.selectedChannelID.map(DirectMessageSidebarSelection.channel) { PadLayout.forModel(voiceModel).drawerIsOpen = false }
\g<2>",
        ),
        text(
            r"(                updateStatus: updateStatus\n            \)\n            [.]frame\(maxWidth: [.]infinity\)\n)(            [.]onGeometryChange)",
            r"\g<1>            .padding(.bottom, PadSafeArea.bottom * 0.3)
\g<2>",
        ),
        text(
            r"(?s)( +)(CurrentUserCapsule\(\n +model: voiceModel,.*?updateStatus: updateStatus\n +\)\n)",
            r"\g<1>if PadNavigationLayout.isTabs {
\g<1>    Color.clear.frame(height: voiceModel.selectedGuildID != nil || voiceModel.showsFavorites ? PadNavigationLayout.switcherHeight : 0).allowsHitTesting(false)
\g<1>} else {
\g<1>\g<2>\g<1>}
",
        ),
    ]),
    ("ChatDetailView.swift", &[
        // The drawer card draws the wallpaper (PadDrawerCardBackground), so it fills the area under the keyboard as one image.
        text(
            r"\n *[.]background [{] ChatWallpaperLayer[(]model: model, channelID: channel[.]id[)] [}](?=\n *[.]overlay[(]alignment: [.]bottom[)] [{]\n *ConversationFooterHost)",
            "",
        ),
        // Secondary grey all but vanishes over a phone's bright wallpaper gradient, with no panel behind it.
        text(
            r#"(Text\(typingState[.]presentation\(in: channelID\) [?][?] \" \"\)\n +[.]font\([.]interface\([.]caption\)\)\n +)[.]foregroundStyle\([.]secondary\)"#,
            r"\g<1>.fontWeight(.medium)
            .foregroundStyle(AnyShapeStyle(.primary.opacity(0.75)))",
        ),
        // A phone's bar is too narrow for the notice and two buttons, so the buttons wrapped.
        text(
            r"(MessageRequestActions\(model: model, channel: channel\)\n *[.]controlSize\([.]small\))",
            r"\g<1>
                        .lineLimit(1)
                        .fixedSize()",
        ),
        // Short conversations sit on the footer, so their last line needs room above the bar.
        text(r"(measuredFooterHeight: floatingFooterHeight\n *\))", r"\g<1> + 12"),
        text(r#""Accept this request to reply[.]""#, r#""Accept to reply.""#),
        text(
            r"(            [}] else [{]\n                composerSlot\n            [}]\n        [}])(\n    [}]\n\n    private var composerSlot)",
            r"\g<1>
        .padding(.bottom, clearsHomeIndicator ? PadSafeArea.bottom * 0.1 + 8 : 0)\g<2>",
        ),
        text(
            r"(                        floatingFooterHeight = height\n                    [}]\n                [}]\n)",
            r"\g<1>                .modifier(PadKeyboardGap())
",
        ),
        text(
            r"(private struct ChatDetailFooter: View [{]\n)",
            r"\g<1>    @Environment(\.padFooterClearsHomeIndicator) private var clearsHomeIndicator
    @AppStorage(PadTypingStyle.classicKey) private var classicTyping = false
",
        ),
        text(
            r"(if model[.]messageAppearance\(for: channel[.]id\) == [.]bubbles)( [{]\n *TypingBubbleIndicatorView)",
            r"\g<1>, !classicTyping\g<2>",
        ),
    ]),
    // A side chat's column already keeps its content above the home indicator.
    ("SideConversationPane.swift", &[
        // The divider parts the pane from the conversation beside it; a phone's pane covers it and drew a line down the screen's edge.
        text(
            r"(\n( +)Divider\(\)\n +[.]ignoresSafeArea\([.]container, edges: [.]top\))",
            r"\g<1>
\g<2>    .opacity(0)",
        ),
        text(
            r"(            case [.]voiceChat, [.]channelPreview:\n                ChatDetailView\(model: model\))\n",
            r"\g<1>
                    .environment(\.padFooterClearsHomeIndicator, false)
",
        ),
    ]),
    // iMessage's own scheme: a phone's sent bubbles are blue whatever the theme's accent is, and received ones gray.
    ("NativeTimelineBubbleLayout.swift", &[
        // The bubble style (SakuraCord, classic, iOS 26) sets the corner radius and the tail's shape.
        text(
            "static var cornerRadius: CGFloat [{] InterfaceScale[.]metric[(]18[)] [}]",
            "static var cornerRadius: CGFloat { InterfaceScale.metric(PadBubbleStyle.current.cornerRadius) }",
        ),
        text(
            r"(        // Start where the straight outer edge meets the bottom corner[.]\n)",
            r"        // Each tail replaces the body's rounded bottom corner, so it covers that whole corner.
        let height = frame.height / InterfaceScale.metric(1)
        let radius = min(PadBubbleStyle.current.cornerRadius, height / 2)
        // Starts on the straight outer edge, so a short or very round bubble does not poke out of its corner.
        let rise = min(height - radius, max(22, radius))
        switch PadBubbleStyle.current {
        case .sakuraCord:
            break
        case .classic:
            // With no straight outer edge to start on, the tail leaves the corner's arc.
            let start = height - 2 * radius < 4 ? radius * 0.6 : rise
            let onArc = start >= radius ? 0 : radius - (radius * radius - (radius - start) * (radius - start)).squareRoot()
            let path = NSBezierPath()
            path.move(to: point(20, start))
            path.line(to: point(onArc, start))
            path.curve(to: point(-6, 0), controlPoint1: point(onArc / 2, start * 0.4), controlPoint2: point(-0.8, 2.4))
            // The underside slants up into the body's rounded corner, which leaves the cusp Messages' tail has.
            path.curve(to: point(18, 7.5), controlPoint1: point(1, 1.6), controlPoint2: point(9, 5.2))
            path.close()
            return path
        case .modern:
            // A thorn hanging below the bubble. Its outer edge leaves the corner arc tangentially, so the join
            // is an S-curve, and the rest has a fixed size whatever the bubble's.
            let arcIn = radius * 0.16
            let arcRise = radius * 0.455
            let path = NSBezierPath()
            path.move(to: point(22, 8))
            path.line(to: point(arcIn, arcRise))
            path.curve(to: point(9.4, 0.3), controlPoint1: point(arcIn + 2.7, arcRise - 4.2), controlPoint2: point(9.4, 4.6))
            path.curve(to: point(8, -5.8), controlPoint1: point(9.4, -1.7), controlPoint2: point(9, -4))
            path.curve(to: point(19.5, 0), controlPoint1: point(11, -4.6), controlPoint2: point(15, -0.8))
            path.line(to: point(26.5, 0))
            path.close()
            return path
        }
\g<1>",
        ),
        // A one-character message gets a round bubble on a phone, as in Messages, rather than one wider than it is tall.
        text(
            "let minimumWidth: CGFloat = InterfaceScale[.]metric[(]28[)]",
            "let minimumWidth: CGFloat = PadBubbleStyle.current.minimumBubbleWidth(lineHeight: oneLineHeight) - horizontalPadding * 2",
        ),
        text(
            "return region[.]isOutgoing [?] [.]sakuraCordAccentColor : incomingFillColor",
            "return region.isOutgoing ? NSColor(srgbRed: 0x58 / 255.0, green: 0x65 / 255.0, blue: 0xF2 / 255.0, alpha: 1) : incomingFillColor",
        ),
        // Chrome lined up with the bubbles follows the phone's narrower gap in NativeTimelineMessageLayout.
        text(
            r"(            columnGap: )(MessageRowLayoutMetrics[.]columnGap[(]\n *timestampGutterWidth: NativeTimelineCompactTimestampMetrics[.]width[(]settings: settings[)]\n *[)])",
            r"\g<1>UIDevice.current.userInterfaceIdiom == .phone ? MessageRowLayoutMetrics.avatarColumnGap : \g<2>",
        ),
        // And the phone's narrower bubble avatar column, as in NativeTimelineMessageLayout.
        text("avatarWidth: MessageRowLayoutMetrics[.]avatarDiameter,", "avatarWidth: avatarDiameter,"),
    ]),
    // A phone shows no hover timestamps in the gutter, so a bubble keeps the avatar's own gap rather than the gutter's width.
    ("NativeTimelineMessageLayout.swift", &[
        text(
            "let columnGap = MessageRowLayoutMetrics[.]columnGap[(]timestampGutterWidth: metrics[.]timestampGutterWidth[)]",
            "let columnGap = usesBubbles ? MessageRowLayoutMetrics.avatarColumnGap : MessageRowLayoutMetrics.columnGap(timestampGutterWidth: metrics.timestampGutterWidth)",
        ),
        // A phone's bubble avatar is smaller than the list's, so its column shrinks to fit it and the avatar
        // keeps the same margin from the screen's edge that an outgoing bubble keeps on the other side.
        text(
            "private var avatarWidth: CGFloat [{] MessageRowLayoutMetrics[.]avatarDiameter [}]",
            "private var avatarWidth: CGFloat { usesBubbles ? NativeTimelineBubbleLayout.avatarDiameter : MessageRowLayoutMetrics.avatarDiameter }",
        ),
    ]),
    ("ChatWorkspaceView.swift", &[
        // Columns fill the screen to the home indicator, which each column's content then clears itself.
        text(
            r"[.]ignoresSafeArea\([.]container, edges: [.]top\)\n(        [.]preference\(key: SupplementaryPaneFramePreferenceKey)",
            r".ignoresSafeArea(.container, edges: [.top, .bottom])
\g<1>",
        ),
        // The divider parts side-by-side columns; a phone's column covers the conversation and drew a line down the screen's edge.
        text(
            r"(\n( +)Divider\(\)\n +[.]ignoresSafeArea\([.]container, edges: [.]top\))",
            r"\g<1>
\g<2>    .opacity(0)",
        ),
        // A phone's member list and search results cover the conversation, so they take the screen's width.
        text(r"[.]frame\(width: ChatChromeMetrics[.]memberListWidth\)", ".frame(minWidth: 0, maxWidth: .infinity)"),
        // A phone's column covers the conversation with the theme itself, not a flat tint of it.
        text(
            r"content: AnyView\(columnContent\(column\)\)",
            r#"content: AnyView(columnContent(column).background {
                        SakuraCordThemeBackground().ignoresSafeArea()
                        // Opaque, so side chats need the wallpaper here: the card's is underneath. A thread takes its channel's.
                        if case .sideConversation = column.content, let channelID = model.selectedChannelID {
                            ChatWallpaperLayer(model: model, channelID: channelID)
                        }
                    })"#,
        ),
    ]),
    // The side column draws the channel's wallpaper; a layer looked up by the thread's ID would hide it.
    ("ThreadConversationView.swift", &[
        SKELETON_FADE,
        text(r"\n *[.]background [{] ChatWallpaperLayer[(]model: model, channelID: thread[.]id[)] [}]", ""),
    ]),
    // A touch menu ends at the point it is given; from a toolbar button's leading corner it hung off to the button's left.
    // A phone's typing bubble carries the typist's picture beside it, where an incoming bubble's avatar sits,
    // rather than a stack of avatars inside the bubble; in a DM too, so the bubble moves over to make room.
    // The Experimental page's Stacked Typing Avatars brings the stack back in group conversations.
    ("TypingBubbleIndicator.swift", &[
        text(
            r"(\n    let channel: Channel\n)",
            r#"\g<1>    @AppStorage("dev.sakuracord.typing.stacked-avatars") private var stacksTypingAvatars = false
"#,
        ),
        text(
            r"(        let typists = showsAvatars)\n",
            r"\g<1> && (UIDevice.current.userInterfaceIdiom != .phone || stacksTypingAvatars)
",
        ),
        text(
            r"(incomingBubbleMinX\(\n +showsAvatar: showsAvatars)(,)",
            r"\g<1> || UIDevice.current.userInterfaceIdiom == .phone\g<2>",
        ),
        text(
            r"(        [.]frame\(maxWidth: [.]infinity, alignment: [.]leading\)\n)(        [.]transaction [{] [$]0[.]animation = nil [}]\n)",
            r"\g<1>        .overlay(alignment: .bottomLeading) {
            if UIDevice.current.userInterfaceIdiom == .phone, !(stacksTypingAvatars && showsAvatars), presentation != nil,
               let typist = model.typingState.usersNewestFirst(in: channel.id).first {
                AvatarView(name: typist.displayName, url: typist.avatarURL, size: NativeTimelineBubbleLayout.avatarDiameter, animates: false)
                    .id(typist.id)
                    .padding(.leading, MessageRowLayoutMetrics.horizontalInset)
                    // Level with the bubble's body, above its tail.
                    .padding(.bottom, TypingBubble.size.height - TypingBubble.bodyHeight)
                    .accessibilityHidden(true)
            }
        }
\g<2>",
        ),
    ]),
    ("ThreadToolbarActions.swift", &[
        // A native menu morphs out of its button; the AppKit pop-up menu appears at a point instead.
        text(
            r"(    var body: some View [{]\n)(        Button [{]\n            presenter[.]show\(ThreadActionsMenu[^\n]*\n)",
            r#"\g<1>        PadThreadActionsMenu(menu: ThreadActionsMenu(model: model, thread: thread, surface: surface)) { Label("More", systemImage: "ellipsis") }
    }

    private var popUpBody: some View {
\g<2>"#,
        ),
        text(
            r"at: NSPoint\(x: 0, y: -4\), in: anchor",
            "at: NSPoint(x: anchor.bounds.maxX, y: anchor.bounds.maxY + 4), in: anchor",
        ),
    ]),
    // A phone's timeline runs on under the composer to the screen's edge, rather than ending in a hard line above it.
    ("MessageTimelineView.swift", &[
        SKELETON_FADE,
        text(
            r"([.]scrollEdgeEffectStyle\([.]soft, for: [.]top\)\n +[.]ignoresSafeArea\([.]container, edges: )[.]top\)",
            r"\g<1>UIDevice.current.userInterfaceIdiom == .phone ? [.top, .bottom] : .top)",
        ),
        // The system edge blur reaches down past the toolbar; a phone's fades out a little above the Dynamic Island's middle,
        // at half the status bar's height less 10pt.
        text(
            r"[.]scrollEdgeEffectStyle\([.]soft, for: [.]top\)\n",
            r"\g<0>        .scrollEdgeEffectHidden(UIDevice.current.userInterfaceIdiom == .phone, for: .top)
        .overlay(alignment: .top) {
            if UIDevice.current.userInterfaceIdiom == .phone {
                PadEdgeBlur(edge: .top)
                    .frame(height: max(0, PadSafeArea.top * 0.5 - 10))
                    .ignoresSafeArea(edges: .top)
            }
        }
",
        ),
    ]),
    ("WorkspaceColumnsHost.swift", &[
        text("WorkspaceColumnsGeometry[.]shared", "WorkspaceColumnsGeometry.forWindow(window)"),
        // Too narrow to share: columns slide over the conversation and hide it, opaque.
        text(r"max\(paneWidth, ChatChromeMetrics[.]sideConversationMinimumWidth\)", "padPaneWidth"),
        text(
            r": max\(inspectorWidth, ChatChromeMetrics[.]memberListWidth\)",
            ": padIsNarrow ? bounds.width : min(max(inspectorWidth, ChatChromeMetrics.memberListWidth), bounds.width)",
        ),
        text(
            r"(    private func width\(of column: WorkspaceColumnsHost[.]Column\) -> CGFloat [{]\n)",
            r"    private var padIsNarrow: Bool { PadLayout.isNarrow(bounds.width) }

    private var padPaneWidth: CGFloat {
        padIsNarrow ? bounds.width : max(paneWidth, ChatChromeMetrics.sideConversationMinimumWidth)
    }

\g<1>",
        ),
        text(r"[?] padPaneWidth(\n *: trailingCoverage)", r"? (padIsNarrow ? 0 : padPaneWidth)\g<1>"),
        text(
            r"(private func trailingCoverage\(at time: CFTimeInterval, provisionalStart: CFTimeInterval[?]\) -> CGFloat [{]\n)",
            r"\g<1>        if padIsNarrow { return 0 }
",
        ),
        text(
            r"covered = paneWidth\n",
            r"covered = padIsNarrow ? 0 : paneWidth
",
        ),
        text(
            "island[.]column[.]isDeparting [?] covered : shown",
            "island.column.isDeparting && !padIsNarrow ? covered : shown",
        ),
        text(
            r"(( *)let shown = width [*] island[.]reveal[.]value\(at: time\)\n)",
            r"\g<1>\g<2>island.view.backgroundColor = padIsNarrow && UIDevice.current.userInterfaceIdiom != .phone ? PadLayout.coverColor(isDark: traitCollection.userInterfaceStyle == .dark) : nil
",
        ),
        text(
            r"return AnyView\(content[.]environment\(\\[.]self, environment\)\)",
            r"return AnyView(PadToolbarSafeArea(content: content.environment(\.self, environment)))",
        ),
        // UIHostingController's view is opaque by default; NSHostingController's is transparent.
        text(
            r"(?m)^( *)host[.]sizingOptions = \[\]$",
            r"\g<0>
\g<1>host.view.backgroundColor = .clear",
        ),
        text("translatesAutoresizingMaskIntoConstraints = false", "translatesAutoresizingMaskIntoConstraints = true"),
    ]),
    ("ConversationFooterHost.swift", &[
        // UIHostingController's view is opaque by default; NSHostingController's is transparent.
        text(
            r"(?m)^( *)host[.]sizingOptions = \[\]$",
            r"\g<0>
\g<1>host.view.backgroundColor = .clear",
        ),
        text("translatesAutoresizingMaskIntoConstraints = false", "translatesAutoresizingMaskIntoConstraints = true"),
        // The footer's own padding already clears the screen edge, and the conversation around it already makes room for the
        // keyboard; the host would add either height again, and report a footer as tall as the keyboard.
        text(
            "(?m)^( *)host[.]view[.]backgroundColor = [.]clear$",
            r"\g<0>
\g<1>host.safeAreaRegions = []",
        ),
    ]),
    // A rail row's drag would otherwise claim every touch that moves, leaving none to scroll.
    ("ServerRailDragging.swift", &[
        text(
            r"DragGesture\(minimumDistance: 6, coordinateSpace: [.]global\)\s*[.]onChanged [{] drag[.]changed\(id, [$]0\) [}]\s*[.]onEnded [{] drag[.]ended\(id, [$]0\) [}]",
            "PadRailReorderGesture(changed: { drag.changed(id, $0) }, ended: { drag.ended(id, $0) })",
        ),
        text(
            r"[.]simultaneousGesture\(\s*PadRailReorderGesture",
            r".gesture(
                PadRailReorderGesture",
        ),
        text("_ value: DragGesture[.]Value", "_ value: PadRailDragValue"),
    ]),
    // A concentric shape takes its corners from the phone's screen, so the folder rounds far more than
    // the icons masked inside it, whose corners then poke out; fixed radii keep 17 around 13 inset by 4.
    ("ServerFolderRailView.swift", &[
        text(
            r"ConcentricRectangle\(cornerRadius: (InterfaceScale[.]metric\([^)]*\)(?: [*] \w+)?)",
            r"RoundedRectangle(cornerSize: CGSize(width: \g<1>, height: \g<1>)",
        ),
    ]),
    ("NicknameEditorView.swift", &[
        // The presentation it reads belongs to the core module, so its main-actor isolation applies here.
        text(r"nonisolated enum NicknameEditorCopy", "enum NicknameEditorCopy"),
    ]),
    ("ServerRailView.swift", &[
        // Tabs shows the same servers and actions as a strip along the bottom.
        text(
            r"(?s)(struct ServerRailView: View [{].*?\n)(    var body: some View [{]\n)",
            r"\g<1>    var body: some View {
        if PadNavigationLayout.isTabs { PadServerSwitcher(rail: self) } else { padRailBody }
    }

    @ViewBuilder private var padRailBody: some View {
",
        ),
        text(
            r"cornerRadius: InterfaceScale[.]metric[(]13[)],(\n +animates: isHovering,)",
            r"cornerRadius: InterfaceScale.metric(PadNavigationLayout.isTabs ? 22 : 13),\g<1>",
        ),
        text(
            r"ServerRailBadgedIcon\(mentionCount: guild[.]mentionCount\) [{]",
            "ServerRailBadgedIcon(mentionCount: guild.mentionCount, badgeOffset: PadNavigationLayout.isTabs ? PadStripMarker.badgeOffset : 4) {",
        ),
        // The strip marks a server under its icon, so the side indicator gives up its room there.
        text(
            r"HStack[(]spacing: InterfaceScale[.]metric[(]4[)][)] [{](\n +ServerRailSelectionIndicator[(]\n +isSelected: isSelected,\n +isHovering: isHovering,\n +hasNotification: guild[.]unreadCount > 0\n +[)])",
            r"HStack(spacing: PadNavigationLayout.isTabs ? 0 : InterfaceScale.metric(4)) {\g<1>
                .frame(width: PadNavigationLayout.isTabs ? 0 : nil)
                .clipped()",
        ),
        text(
            r"([.]frame[(]width: )ChatChromeMetrics[.]serverRailWidth(, height: InterfaceScale[.]metric[(]46[)], alignment: )[.]topLeading[)](\n +[.]contentShape[(]Rectangle[(][)][)]\n +[}]\n +[.]buttonStyle[(]ServerRailButtonStyle[(][)][)]\n +[.]overlay [{]\n +ServerContextMenuBridge)",
            r"\g<1>PadNavigationLayout.isTabs ? PadStripMarker.tileWidth : ChatChromeMetrics.serverRailWidth\g<2>PadNavigationLayout.isTabs ? .top : .topLeading)
            .overlay(alignment: .bottom) {
                if PadNavigationLayout.isTabs, !hidesIndicator {
                    PadStripMarker(isSelected: isSelected, isUnread: guild.unreadCount > 0)
                }
            }\g<3>",
        ),
        // The server menu's About page is a phone sheet; the Mac has none.
        text(
            r"    @State private var folderSettings: GuildFolder[?]\n",
            "\\g<0>    @State private var aboutGuild: Guild?\n",
        ),
        text(
            r"                leaveServer: [{] guild in invites[.]leaveConfirmation = guild [}],\n",
            "                showAbout: { aboutGuild = $0 },\n\\g<0>",
        ),
        text(
            r"        [.]windowModal\(item: [$]folderSettings,",
            "        .modifier(PadServerAboutSheet(model: model, guild: $aboutGuild))\n\\g<0>",
        ),
        text(
            r"( *)AddServerRailButton\(action: joinServer\)\n",
            r"\g<0>\g<1>PadServerDiscoveryRailButton()
",
        ),
        // The Add Server tile opens a menu that also creates servers.
        text(
            r"    @State private var folderSettings: GuildFolder[?]\n",
            r"\g<0>    @State private var serverCreation: PadServerCreation?
",
        ),
        text(
            r"            joinServer: [{] invites[.]showsJoinDialog = true [}],\n",
            r"            createServer: { serverCreation = PadServerCreation() },
\g<0>",
        ),
        text(r"        [.]windowModal\(item: [$]folderSettings", r"        .modifier(PadServerCreationHost(model: model, creation: $serverCreation))
\g<0>"),
        text(r"    var joinServer: \(\) -> Void = [{][}]\n", r"    var createServer: () -> Void = {}
\g<0>"),
        text(r"AddServerRailButton\(action: joinServer\)", "AddServerRailButton(createServer: createServer, joinServer: joinServer)"),
        // The rail's home tile is a control, so it is interactive Liquid Glass, tinted when selected.
        // A concentric shape gives the interactive glass a circular highlight inside the tile; a plain
        // rounded rectangle, like the Add Server tile's, keeps it to the tile's own edge.
        text(
            r"[.]background\(\n\s+home[.]isSelected\n\s+[?] SakuraCordAccentColor[.]color\n\s+: Color[.]secondary[.]opacity\(0[.]16\),\n\s+in: (ConcentricRectangle\(cornerRadius: InterfaceScale[.]metric\(13\), style: [.]continuous\))\n\s+[)]",
            ".glassEffect(home.isSelected ? .regular.tint(PadAccent.vivid.opacity(0.5)).interactive() : .regular.interactive(), in: .rect(cornerRadius: InterfaceScale.metric(13), style: .continuous))",
        ),
        // The Favorites tile is a control like the home tile, so it gets the same interactive Liquid Glass.
        text(
            r"[.]background\(\n\s+isSelected [?] SakuraCordAccentColor[.]color : Color[.]secondary[.]opacity\(0[.]16\),\n\s+in: ConcentricRectangle\(cornerRadius: InterfaceScale[.]metric\(13\), style: [.]continuous\)\n\s+[)]",
            ".glassEffect(isSelected ? .regular.tint(PadAccent.vivid.opacity(0.5)).interactive() : .regular.interactive(), in: .rect(cornerRadius: InterfaceScale.metric(13), style: .continuous))",
        ),
        // iPadOS draws the hard edge as a visible box over the window's corner, and a phone's soft edge
        // fades the topmost server icons out entirely while their badges stay drawn.
        text(
            r"[.]scrollEdgeEffectStyle\([.]hard, for: [.]top\)",
            r".scrollEdgeEffectHidden(UIDevice.current.userInterfaceIdiom != .phone, for: .top)
        .mask {
            VStack(spacing: 0) {
                if UIDevice.current.userInterfaceIdiom == .phone {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: PadSafeArea.top)
                }
                Rectangle()
            }
            .ignoresSafeArea(.container, edges: .all)
        }
        // A scroll view clips at its own bounds, so on a phone it reaches up under the status bar,
        // starting its icons below it; a soft edge and a fade take icons and their badges out beneath the clock.
        // The drawer lays the rail out below the status bar, leaving it no inset to ignore there.
        .contentMargins(.top, PadSafeArea.top, for: .scrollContent)
        .padding(.top, -PadSafeArea.top)",
        ),
        // A rounded capsule, not a full-width hairline, sets the DMs apart from the servers below.
        text(
            r"Divider\(\)[.]padding\([.]horizontal, InterfaceScale[.]metric\(12\)\)",
            "Capsule().fill(.quaternary).frame(height: 2).padding(.horizontal, InterfaceScale.metric(18))",
        ),
        text(
            r"[.]onScrollPhaseChange [{] _, phase in\n\s+if drag[.]isScrolling",
            r".scrollDisabled(drag.draggedID != nil)
        \g<0>",
        ),
        // The rail runs under the home indicator and the display's rounded corner, so its last tile (Add Server) was cut off by them.
        text(
            r"(            [.]padding[(][.]bottom, InterfaceScale[.]metric[(]12[)])([)]\n            [.]animation[(]reduceMotion [?] nil : ServerRailAnimations[.]folderExpansion)",
            r"\g<1> + PadSafeArea.bottom\g<2>",
        ),
    ]),
    // UIKit draws text for a top-left origin, which this bitmap context doesn't have.
    ("DiscordComponentControls.swift", &[
        text(
            r"(NSGraphicsContext[.]current = context\n)( *)(NSColor[.]clear[.]setFill\(\)\s*NSRect\(\s*x: 0,\s*y: 0,\s*width: (atlasW|w)idth,\s*height: (atlasHeight|height))",
            r"\g<1>\g<2>context.cgContext.translateBy(x: 0, y: CGFloat(\g<5>))
\g<2>context.cgContext.scaleBy(x: 1, y: -1)
\g<2>\g<3>",
        ),
    ]),
    // A text field's baseline sits apart from the symbol's on iPadOS.
    ("PollCreationView.swift", &[
        text(
            r#"HStack\(alignment: [.]firstTextBaseline, spacing: InterfaceScale[.]metric\(11\)\) [{](\s*Image\(systemName: "chart[.]bar[.]xaxis"\))"#,
            r"HStack(alignment: .center, spacing: InterfaceScale.metric(11)) {\g<1>",
        ),
    ]),
    // A touch can come to rest at the loaded edge without a gesture starting there,
    // which is the only intent macOS looks for, and newer pages then never load.
    ("NativeMessageTimelineCoordinatorScrolling.swift", &[
        // A resize that lands while a SwiftUI update is applying (the keyboard's, as the first typed character
        // updates the composer) was recorded and dropped, so the list was never pinned to the new bottom.
        text(
            r"            lastViewportSize = viewportSize\n            guard !isApplyingUpdate else [{] return true [}]\n",
            r"            guard !isApplyingUpdate else {
                Task { @MainActor [weak self] in _ = self?.reconcileViewportGeometryIfNeeded() }
                return true
            }
            lastViewportSize = viewportSize
",
        ),
        // The canvas spans the whole document, so scrolling never jumps a window that repaints
        // every row at once; NSViewportBackingView draws only the tiles that come into reach.
        text("static let overscan: CGFloat = 320", "static let overscan: CGFloat = 1_000_000"),
        text(
            r"(let hasIntent = switch direction [{]\s*case [.]earlier: hasEarlierHistoryScrollIntent\s*case [.]later: )hasLaterHistoryScrollIntent",
            r"\g<1>initialPositionConversation == parent.conversation",
        ),
        // A touch drag carries no mouse event, so read intent comes from the finger itself;
        // otherwise a held backlog is never released and the channel stays unread.
        text(
            r" *let eventType = scrollView[.]window[?][.]currentEvent[?][.]type [?][?] NSApp[.]currentEvent[?][.]type\n",
            "",
        ),
        text(
            "guard eventType == [.]leftMouseDown [|][|] eventType == [.]leftMouseDragged,",
            "guard scrollView.isTracking || scrollView.isDecelerating,",
        ),
        // UIScrollView moves its own offset after a send (composer and inset changes), which
        // would end the send flight at once; a drag still ends it through live-scroll start.
        text(
            r"(canvas[?][.]dismissOffscreenReactionPopovers\(\)\n\s*)canvas[?][.]dismissHoverPresentationForScroll\(\)",
            r"\g<1>if canvas?.sendTransitions.isEmpty != false { canvas?.dismissHoverPresentationForScroll() }",
        ),
    ]),
    // Being the key window is too narrow on iPadOS, where a visible app in Stage Manager
    // need not hold key status, and a watched stream would never receive video.
    ("AppModelScreenSharing.swift", &[
        text("let isEnabled = mainWindowIsActive && intent[.]isEnabled", "let isEnabled = intent.isEnabled"),
    ]),
    // The symbol supplies only its shape; a translucent palette color doesn't reach it reliably.
    ("NativeTimelineRowPainterComponents.swift", &[
        text(r"paletteColors:\s*\[resolvedColor\]", "paletteColors: [resolvedColor.withAlphaComponent(1)]"),
        text(
            r"(from image: NSImage,\s*scale: CGFloat,\s*appearance: NSAppearance)(\s*\) -> NSImage[?])",
            r"\g<1>,
        resolvedColor: NSColor\g<2>",
        ),
        text(
            r"(from: configuredImage,\s*scale: CGFloat\(scaleQuarter\) / 4,\s*appearance: appearance)(\s*\))",
            r"\g<1>,
            resolvedColor: resolvedColor\g<2>",
        ),
        text(
            r"(hints: \[[.]interpolation: NSImageInterpolation[.]high\]\s*\)\n)( *)graphics[.]flushGraphics\(\)",
            r"\g<1>\g<2>resolvedColor.setFill()
\g<2>UIRectFillUsingBlendMode(CGRect(origin: .zero, size: size), .sourceIn)
\g<2>graphics.flushGraphics()",
        ),
        text(
            r"systemSymbol\(\s*SakuraCordSystemSymbol[.]emojiFaceGrinning,\s*in: NativeTimelineReactionAddControlGeometry[.]iconFrame\(in: frame\),\s*color: NSColor[.]labelColor[.]withAlphaComponent\(0[.]8\),\s*inset: 0,\s*weight: [.]medium\s*\)",
            "PadCenteredSymbol.draw(SakuraCordSystemSymbol.emojiFaceGrinning, in: frame, visibleHeight: InterfaceScale.metric(15), color: NSColor.labelColor.withAlphaComponent(0.8))",
        ),
    ]),
    // iPadOS has no browser to look up; opening a web URL already goes to the default one.
    // A phone's width fits one column of compact cards; 16:9 cards left a few small tiles floating in padding.
    ("VoiceChannelView.swift", &[
        text(
            r"LazyVGrid\(columns: columns, spacing: InterfaceScale[.]metric\(12\)\) [{]",
            "VStack(spacing: InterfaceScale.metric(12)) {",
        ),
        text(
            r"[.]aspectRatio\(16 / 9, contentMode: [.]fit\)\n",
            r".frame(height: InterfaceScale.metric(132))
",
        ),
    ]),
    // The footer overlaid its Start Sharing button on the settings buttons, and their labels wrapped; on a phone they stack.
    ("ScreenShareWindowOverlay.swift", &[
        text(
            r"        ZStack [{]\n            HStack\(spacing: InterfaceScale[.]metric\(10\)\) [{]\n                settingsButton\(",
            r"        VStack(spacing: InterfaceScale.metric(10)) {
            HStack(spacing: InterfaceScale.metric(8)) {
                settingsButton(",
        ),
        text(
            r"            HStack [{]\n                Spacer\(\)\n                primaryButton\n            [}]\n",
            r"            primaryButton
",
        ),
        text(
            r"( *)[.]font\([.]interface\([.]callout\)[.]weight\([.]medium\)\)\n",
            r"\g<0>\g<1>.lineLimit(1)
\g<1>.minimumScaleFactor(0.8)
",
        ),
        text(
            r"[.]padding\([.]horizontal, InterfaceScale[.]metric\(14\)\)\n( +)[.]frame\(height: InterfaceScale[.]metric\(40\)\)",
            r".padding(.horizontal, InterfaceScale.metric(10))
\g<1>.frame(height: InterfaceScale.metric(40))",
        ),
    ]),
    // A tall phone left a 16:9 tile floating in a square frame with empty bands above and below; the tile fills its frame instead,
    // and one participant gets the whole area.
    ("VoiceVideoGrid.swift", &[
        text(
            r"(?s)(private struct VoiceParticipantTile: View [{].*?)[.]aspectRatio\(16 / 9, contentMode: [.]fit\)\n",
            r"\g<1>",
        ),
        text(
            r"(        guard !spans[.]isEmpty else [{] return VoiceGridLayout\(frames: \[\]\) [}]\n)",
            r"\g<1>        if spans == [1] {
            return VoiceGridLayout(frames: [CGRect(x: padding, y: padding, width: max(1, size.width - padding * 2), height: max(1, size.height - padding * 2))])
        }
",
        ),
    ]),
    ("MediaViewerActions.swift", &[
        // Photos takes images and videos from a temporary copy, beside the Files picker's folder save.
        text(
            r"import Foundation\n",
            r"import Foundation
import Photos
",
        ),
        text(
            r"nonisolated enum MediaSaveDestination: Sendable [{]\n    case saveAs\n",
            r"extension RichMediaItem {
    var canSaveToPhotos: Bool {
        switch kind {
        case .image, .video: true
        default: false
        }
    }
}

nonisolated enum MediaSaveDestination: Sendable {
    case photos
    case saveAs
",
        ),
        text(
            r"        case [.]defaultFolder:\n",
            r#"        case .photos:
            // Photos reads a video's type from its extension, and a title such as "Clip at 20.30.46" hides the real one.
            destination = FileManager.default.temporaryDirectory.appendingPathComponent(
                "\(UUID().uuidString)-" + MediaViewerFilePolicy.suggestedFilename(title: "", sourceURL: item.url, contentType: item.contentType)
            )
        case .defaultFolder:
"#,
        ),
        text(
            r"        if settings[.]revealsCompletedDownloads [{]\n",
            r"        if saveDestination == .photos {
            defer { try? FileManager.default.removeItem(at: destination) }
            // Photos identifies image data by its contents, so a missing or wrong extension can't make it refuse the image.
            let imageData = item.kind == .video ? nil : try Data(contentsOf: destination)
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                // Photos runs this on its own queue, so it can't be main-actor isolated.
                if let imageData {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: imageData, options: nil)
                } else {
                    _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: destination)
                }
            }
            return destination
        }
        if settings.revealsCompletedDownloads {
",
        ),
        // runModal spins the main run loop, which hangs the app when the picker cannot present over the menu that opened it.
        text(
            r"        let response = panel[.]runModal[(][)]\n",
            r"        let response = await panel.begin()
",
        ),
        text(
            r"(?s)static func openInBrowser\(_ url: URL\) [{].*?\n    [}]\n",
            r"static func openInBrowser(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
",
        ),
    ]),
    // A UIControl keeps its touches, so the press arrives as a control event, and the
    // point below the button is a positive y in UIKit's top-left coordinates.
    ("MediaViewerMoreMenuButton.swift", &[
        text(
            r"( *)button[.]action = #selector\(Coordinator[.]showMenu\(_:\)\)",
            r"\g<0>
\g<1>button.addTarget(context.coordinator, action: #selector(Coordinator.showMenu(_:)), for: .touchUpInside)",
        ),
        text(
            r"makeMenu\(\)[.]popUp\(\s*positioning: nil,\s*at: NSPoint\(x: 0, y: -4\),\s*in: sender\s*\)",
            r"let anchor: NSView = sender.window?.contentView ?? sender
            makeMenu().popUp(positioning: nil, at: sender.convert(NSPoint(x: 0, y: sender.bounds.maxY + 4), to: anchor), in: anchor)",
        ),
        text(
            r"(?s)    override func mouseDown\(with event: NSEvent\) [{].*?\n    [}]\n\n    override func rightMouseDown\(with event: NSEvent\) [{] mouseDown\(with: event\) [}]\n",
            "",
        ),
    ]),
    ("GeneralInputSettingsServices.swift", &[
        text(
            r"var checksSpelling = false\n    var correctsSpellingAutomatically = false",
            r"var checksSpelling = true
    var correctsSpellingAutomatically = true",
        ),
    ]),
    ("ComposerTextView.swift", &[
        // Writing Tools stays off on the Mac composer; on the phone it is part of the keyboard's suggestions.
        text("textView[.]writingToolsBehavior = [.]none", "textView.writingToolsBehavior = .complete"),
        // The SwiftUI selection can lag a move behind the caret; applying it while the draft is unchanged and focused
        // snapped the caret back to the previous line. It still applies after an edit made elsewhere (mention, emoji, translation).
        text(
            r"(        if )(ComposerEmojiAttributedText[.]serialize[(]textView[.]attributedString[(][)][)] != text\n)",
            r"        let isEditingInPlace = textView.isFirstResponder && ComposerEmojiAttributedText.serialize(textView.attributedString()) == text
\g<1>\g<2>",
        ),
        text(
            r"(            if textView[.]selectedRange[(][)] != displayed) [{]\n",
            r"\g<1>, !isEditingInPlace {
",
        ),
        // A draft restored into the view never passes through textDidChange, so its height would stay at one line.
        text(
            r"( *)textView[.]textStorage[?][.]setAttributedString\(replacement\)\n",
            r"\g<0>\g<1>textView.invalidateIntrinsicContentSize()
\g<1>textView.enclosingScrollView?.invalidateIntrinsicContentSize()
",
        ),
        // The software keyboard rises only when the reader taps the composer, not on every channel change.
        text(
            r"(            if parent[.]isFocused) [{]\n(                Task [{] @MainActor \[weak textView\] in)",
            r"\g<1>, UIDevice.current.userInterfaceIdiom != .phone {
\g<2>",
        ),
        text(
            r"(( *)let textView = ComposerNSTextView\(frame: [.]zero, textContainer: textContainer\)\n)",
            r"\g<1>\g<2>textView.textDropDelegate = PadComposerDrops.refusing
",
        ),
        // UIKit returns focus to the composer when a menu closes, even with a modal open over it.
        text(
            r"(final class ComposerNSTextView: ComposerFocusReportingTextView [{]\n)",
            r"\g<1>    override var canBecomeFirstResponder: Bool {
        WindowModalCoordinator.allowsInput(for: self) && super.canBecomeFirstResponder
    }

    private let padAnimatedEmoji = PadAnimatedEmojiOverlay()

    override func layoutSubviews() {
        super.layoutSubviews()
        padAnimatedEmoji.sync(in: self)
    }

",
        ),
        text(r"layoutManager[.]usedRect\(for: textContainer\)[.]maxY", "textView.ak_fittingTextHeight(width: proposedWidth)"),
        text(
            "guard let textView = responder as[?] NSTextView else [{] return false [}]",
            "guard let textView = responder as? NSTextView else { return responder is UITextField }",
        ),
        text(
            r"(?s)private func readAttachments\(from pasteboard: NSPasteboard\) -> Bool [{].*?\n    [}]\n",
            r"private func readAttachments(from _: NSPasteboard) -> Bool {
        guard receivesAttachments, let onReceiveAttachments else { return false }
        let providers = PadPasteboardAttachments.providers()
        guard !providers.isEmpty else { return false }
        PadPasteboardAttachments.receive(providers) { batch in
            if !onReceiveAttachments(.owned(batch), false) { batch.discard() }
        }
        return true
    }

    override func paste(_ sender: Any?) {
        if !readAttachments(from: .general) { super.paste(sender) }
    }
",
        ),
    ]),
    ("InterfaceScale.swift", &[
        // Read at arm's length on a tablet: 100% in Settings is a little larger than on macOS.
        text(
            r"(registrar[.]access\(self, keyPath: \\[.]factor\)\n( *))return storage[.]withLock [{] [$]0 [}]",
            r"\g<1>return (storage.withLock { $0 } * 1.1 * 100).rounded() / 100",
        ),
        text("let isDefault = InterfaceScale[.]factor == 1 [|][|] isNested", "let isDefault = isNested"),
        text(
            r"if !isDefault [{] size = InterfaceScale[.]controlSize\(size\) [}]",
            "if !isDefault { size = InterfaceScale.controlSize(size == .regular ? .small : size) }",
        ),
        text(
            r"guard InterfaceScale[.]factor != 1 else [{]\s*return [.]system\(style, design: design, weight: weight\)\s*[}]\s*",
            "",
        ),
    ]),
    ("ChatChromeMetrics.swift", &[
        text("static let toolbarIconButtonWidth: CGFloat = 37", "static let toolbarIconButtonWidth: CGFloat = 44"),
        // A phone is narrower than the macOS picker, which would otherwise be clipped on both sides.
        text(
            r"static var emojiPickerWidth: CGFloat [{] InterfaceScale[.]metric\(520\) [}]",
            "static var emojiPickerWidth: CGFloat { min(InterfaceScale.metric(520), UIScreen.appBounds.width - 24) }",
        ),
        text(
            "static let sidebarTitleCenterY: CGFloat = 25",
            "static var sidebarTitleCenterY: CGFloat { UIWindow.ak_toolbarCenterY }",
        ),
    ]),
    ("SakuraCordSignInExperience.swift", &[
        // The form follows Continue quickly instead of after a long fade.
        text(r"[.]smooth\(duration: 0[.]9\)", ".smooth(duration: 0.4)"),
        // Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        text("SakuraCordThemeStore[.]shared[.]activeTheme", "SakuraCordGradientTheme.defaultTheme"),
        // A floating control bar: Liquid Glass, with room for a phone's touch targets.
        text(
            r#"(Label\(\"Offline preview\", systemImage: \"network[.]slash\"\)\n\s+[.]foregroundStyle\([.]secondary\))"#,
            r"\g<1>
                .labelStyle(.iconOnly)",
        ),
        text(
            r#"HStack\(spacing: InterfaceScale[.]metric\(12\)\) [{](\n\s+Label\(\"Offline preview)"#,
            r"HStack(spacing: InterfaceScale.metric(18)) {\g<1>",
        ),
        text(
            r"[.]font\([.]interface\([.]caption\)\)\n(\s+)[.]controlSize\([.]small\)\n\s+[.]padding\([.]horizontal, InterfaceScale[.]metric\(14\)\)\n\s+[.]padding\([.]vertical, InterfaceScale[.]metric\(8\)\)\n\s+[.]background\([.]regularMaterial, in: Capsule\(\)\)",
            r".font(.interface(.subheadline))
\g<1>.padding(.horizontal, InterfaceScale.metric(20))
\g<1>.padding(.vertical, InterfaceScale.metric(12))
\g<1>.glassEffect(.regular.interactive(), in: Capsule())",
        ),
        text(
            r"(?s)Rectangle\(\)\s*[.]fill\(colorScheme == [.]dark [?] Color\(hex: 0x101018\) : Color\(hex: 0xF6F5FA\)\)\s*[.]colorEffect\(ShaderLibrary[.]bundle\([.]module\)[.]sakuraSignInLight\(.*?\)\)\n",
            r#"MetalShaderSurface(
                function: "sakuraSignInLight",
                elapsed: elapsed,
                colors: [colors[0], colors[colors.count / 2], colors[colors.count - 1]],
                scalar: colorScheme == .dark ? 1 : 0,
                base: colorScheme == .dark ? Color(hex: 0x101018) : Color(hex: 0xF6F5FA)
            )
"#,
        ),
    ]),
    ("SakuraCordAuthenticationComponents.swift", &[
        // Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        text("SakuraCordThemeStore[.]shared[.]activeTheme", "SakuraCordGradientTheme.defaultTheme"),
        // The card is Liquid Glass tinted by the theme, rather than a frosted material under a painted gradient.
        text(
            r"(?s)\n        let cardColors = .*?\n        [}]\n",
            r"
",
        ),
        text(
            r"(?s)[.]background\(\s*[.]regularMaterial,.*?[.]shadow\([^\n]*\n",
            r".glassEffect(.regular.tint(firstColor.opacity(0.14)), in: .rect(cornerRadius: SakuraCordAuthenticationMetrics.cardRadius))
            .containerShape(.rect(cornerRadius: SakuraCordAuthenticationMetrics.cardRadius))
",
        ),
        // A phone-width card cannot spare the macOS inset on each side.
        text(
            r"static var cardInset: CGFloat [{] InterfaceScale[.]metric\(36\) [}]",
            "static var cardInset: CGFloat { InterfaceScale.metric(20) }",
        ),
        text(
            r"(?s)Rectangle\(\)\s*[.]fill\([.]white\)\s*[.]colorEffect\(ShaderLibrary[.]bundle\([.]module\)[.]sakuraAuthenticationLoading\(.*?\)\)\n",
            r#"MetalShaderSurface(
                            function: "sakuraAuthenticationLoading",
                            elapsed: elapsed,
                            colors: [colors[0], colors[colors.count - 1]],
                            scalar: intensity
                        )
"#,
        ),
    ]),
    ("SakuraCordWelcomePetalAtlas.swift", &[
        // Sized for a wide window; on a phone the wordmark can fill most of the width.
        text(r"min\(fontSize, width [*] 0[.]112\)", "min(fontSize, width * 0.18)"),
    ]),
    ("GradientThemeEditor.swift", &[
        // The ring and both dials sit in one row, which at macOS sizes is wider than a phone. A phone's width
        // does not grow with the interface size, so there the row keeps fixed points rather than crowding at larger sizes.
        with(r"static var (diameter|sideControlDiameter|brightnessTickRadius|brightnessIndicatorWidth|brightnessIndicatorHeight|intensityTrackHeight): CGFloat [{] InterfaceScale[.]metric\((\d+)\) [}]", |m| {
            let size = match &m[1] {
                "diameter" => 180,
                "sideControlDiameter" => 56,
                "brightnessTickRadius" => 22,
                "brightnessIndicatorWidth" => 16,
                "brightnessIndicatorHeight" => 8,
                "intensityTrackHeight" => 100,
                name => panic!("no phone size for GradientThemeEditor's {name}"),
            };
            format!("static var {}: CGFloat {{ {size} }}", &m[1])
        }),
        // The title and its buttons do not fit one phone-width row, so the buttons go below it.
        text(
            r"HStack\(alignment: [.]center\) [{](\n\s+VStack\(alignment: [.]leading, spacing: InterfaceScale[.]metric\(3\)\))",
            r"(UIDevice.current.userInterfaceIdiom == .phone ? AnyLayout(VStackLayout(alignment: .leading, spacing: InterfaceScale.metric(12))) : AnyLayout(HStackLayout(alignment: .center))) {\g<1>",
        ),
        text(
            r"Spacer\(minLength: InterfaceScale[.]metric\(16\)\)(\n\s+HStack\(spacing: InterfaceScale[.]metric\(8\)\) [{]\n\s+ThemeRandomizeButton)",
            r"if UIDevice.current.userInterfaceIdiom != .phone { Spacer(minLength: InterfaceScale.metric(16)) }\g<1>",
        ),
    ]),
    ("MemberProfilePopover.swift", &[
        // At the end of the card, Message and Add Friend sat below the bio and roles, out of sight; on another
        // person's card they follow the name.
        text(
            r"(                [.]zIndex[(]10[)]\n\n)(                if isLoading [{]\n)",
            r"\g<1>                if layout == .popover && !isCurrentUser { footer }

\g<2>",
        ),
        text(
            r"(Spacer[(]minLength: 0[)] [}]\n                )footer\n",
            r"\g<1>if layout != .popover || isCurrentUser { footer }
",
        ),
        // The sheet's pull-to-close reads only its own scroll position, so the card takes the profile's full height
        // and the sheet does all the scrolling; a capped inner scroll closed the card from mid-profile.
        text(r"height: min\(\n\s+(contentHeight [+] surfaceInset \* 2),\n\s+maximumPopoverHeight\n\s+\)", r"height: \g<1>"),
        text(
            r"([.]scrollIndicators\(editorModal == nil [^\n]+\n)",
            r"\g<1>        .scrollBounceBehavior(.basedOnSize)
",
        ),
        // An inset surface over the theme read as a second card behind the profile, so on a phone it fills the card.
        text(
            r"(?s)(    private var surfaceInset: CGFloat [{]\n)        switch layout [{]\n.*?\n        [}]\n",
            r"\g<1>        0
",
        ),
        // The banner image is a UIKit layer that trails the sliding card by a frame, so the gradient under it
        // flashed several colours at its edges; with an image, one flat accent tone sits behind it instead.
        text(
            r"(                if )(usesSolidAccent)(, let accentHex [{]\n                    Color[(]hex: accentHex[)])",
            r"\g<1>(usesSolidAccent || url != nil)\g<3>",
        ),
        // The card is already the whole profile on a phone; the corner button only reopened it behind the sheet.
        text(
            r"(    private var profileExpansionButton: some View [{]\n        if openProfile != nil)",
            r"\g<1>, UIDevice.current.userInterfaceIdiom != .phone",
        ),
        // Controls floating over the banner are Liquid Glass.
        text(r"[.]background\([.]regularMaterial, in: (Circle|Capsule)\(\)\)", r".glassEffect(.regular, in: \g<1>())"),
        // A phone's profile card spans the screen, its theme reaching the card's edges and following its corners.
        text(
            r"(    private var width: CGFloat [{]\n        )Self[.]preferredWidth",
            r"\g<1>layout == .popover ? UIScreen.appBounds.width : Self.preferredWidth",
        ),
        // Its theme reaches the screen's bottom edge, so it clears the home indicator itself.
        with(r"(            [.]frame\(minHeight: layout == [.]popover [?] InterfaceScale[.]metric\(236\) : 0, alignment: [.]top\)\n            [.]padding\([.]bottom, bottomPadding)\)", |m| {
            let clears_home_indicator = "(layout == .popover ? max(bottomPadding, PadSafeArea.bottom) : bottomPadding)";
            m[1].replace("bottomPadding", clears_home_indicator) + ")"
        }),
        text(
            r"(        guard layout == [.]expanded else [{] return )ConcentricRectangle\(cornerRadius: innerCornerRadius\)( [}])",
            r"\g<1>layout == .popover ? ConcentricRectangle(corners: .concentric(minimum: .fixed(innerCornerRadius)), isUniform: false) : ConcentricRectangle(cornerRadius: innerCornerRadius)\g<2>",
        ),
        // The editor's card spans the sheet on a phone, so its content takes the card's width, not the popover's 330, and the preview/editor divider has nothing beside it.
        text(
            r"(            if layout == [.]expanded)( [{]\n                Rectangle\(\)[.]fill\([.]separator\)[.]frame\(width: 1\))",
            r"\g<1> && UIDevice.current.userInterfaceIdiom != .phone\g<2>",
        ),
        text(
            r"if editor != nil [{]\n( +)profileScrollContent\(width: width - surfaceInset \* 2\)",
            r"if editor != nil && UIDevice.current.userInterfaceIdiom != .phone {
\g<1>profileScrollContent(width: width - surfaceInset * 2)",
        ),
        text(
            r"profileContent[.]frame\(width: width, height: contentHeight [+] surfaceInset \* 2, alignment: [.]top\)",
            "profileContent.frame(height: contentHeight + surfaceInset * 2, alignment: .top)",
        ),
        // Your own card edits your status in place, with an Add Status bubble when there is none.
        text(
            "if editor != nil [|][|] member[.]customStatus[?][.]isEmpty == false [{]",
            "if editor != nil || member.customStatus?.isEmpty == false || UIDevice.current.userInterfaceIdiom == .phone {",
        ),
        text(
            r#"                        ProfileStatusBubble\(\n                            text: member[.]customStatus [?][?] \"\",\n                            surfaceColor: avatarCutoutColor, width: statusBubbleWidth,\n                            isExpandedProfile: isExpandedProfile\n                        \)\n"#,
            r"                        PadOwnStatusControl(member: member, surfaceColor: avatarCutoutColor, width: statusBubbleWidth, isExpandedProfile: isExpandedProfile)
",
        ),
        // Your own card shows the song this phone is sharing.
        text(
            r"Array\(member[.]activities[.]enumerated\(\)\)",
            "Array((isCurrentUser ? AppleMusicPresence.shared.addingSharedSong(to: member.activities) : member.activities).enumerated())",
        ),
    ]),
    // A phone stacks the tiles under their label, where a leading-pinned pair left the card's right side empty.
    ("MessageAppearancePicker.swift", &[
        text(
            r"(        [.]fixedSize\(\)\n)(    [}]\n[}]\n\nprivate struct MessageAppearanceCard)",
            r"\g<1>        .frame(maxWidth: .infinity)
\g<2>",
        ),
    ]),
    ("ComposerCharacterCounter.swift", &[
        text(r"[.]background\([.]regularMaterial, in: Capsule\(\)\)", ".glassEffect(.regular, in: Capsule())"),
    ]),
    // A phone's status editor opens as a sheet that grows out of the bubble, as UIKit does for a glass button, not a popover floating above it.
    ("ProfileCustomStatusEditor.swift", &[
        text(
            r"(    @State private var isPresented = false\n    @State private var isHovered = false\n)",
            r"\g<1>    @Namespace private var statusMorph
",
        ),
        text(
            r"StableAnchoredPopoverPresenter\(isPresented: isPresented, configuration: [.]toolbarPanel, onDismiss: [{] isPresented = false [}], content: [{]\n( +)ProfileCustomStatusEditor",
            r"StableAnchoredPopoverPresenter(isPresented: isPresented && UIDevice.current.userInterfaceIdiom != .phone, configuration: .toolbarPanel, onDismiss: { isPresented = false }, content: {
\g<1>ProfileCustomStatusEditor",
        ),
        text(
            r#"(        [.]accessibilityLabel\(profile[.]customStatus == nil [?] \"Add custom status\" : \"Edit custom status\"\)\n)"#,
            r#"\g<1>        .matchedTransitionSource(id: "status", in: statusMorph)
        .sheet(isPresented: UIDevice.current.userInterfaceIdiom == .phone ? $isPresented : .constant(false)) {
            ProfileCustomStatusEditor(editor: editor, profile: profile)
                .environment(\.colorScheme, colorScheme)
                .environment(\.locale, locale)
                .navigationTransition(.zoom(sourceID: "status", in: statusMorph))
                .presentationDetents([.height(190)])
        }
"#,
        ),
        text(
            r"(    @FocusState private var isTextFocused: Bool\n)",
            r"\g<1>    @Environment(\.dismiss) private var dismissSheet
",
        ),
        text(r"popover[?][.]dismiss[?]\(\)", "if let dismiss = popover?.dismiss { dismiss() } else { dismissSheet() }"),
        text(
            r"(        [.]onDisappear [{] popover[?][.]escapeAction = nil [}]\n)",
            r"\g<1>        .task { if UIDevice.current.userInterfaceIdiom == .phone { isTextFocused = true } }
",
        ),
    ]),
    ("ProfileDisplayName.swift", &[
        // The name is laid out bottom-up for an unflipped AppKit view, but a UIKit context is top-down.
        text(
            r"(        guard let context = NSGraphicsContext[.]current[?][.]cgContext, let naturalLayout else [{] return [}]\n)",
            r"\g<1>        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
",
        ),
    ]),
    ("InterfaceSettingsPage.swift", &[
        text(
            r#"            Toggle\(\"Reply shadow\", isOn: \$value[.]replyShadow\)\n[^\n]*\n[^\n]*[.]settingsControlAnchor\([.]replyShadow, state: state\)\n"#,
            "",
        ),
        // Bubble layouts take a shape: SakuraCord's own, the classic iMessage tail, or iOS 26's.
        text(
            r"(                [.]settingsControlAnchor\([.]outgoingBubbleColor, state: state\)\n)",
            r"\g<1>
            PadBubbleStylePicker()
",
        ),
    ]),
    ("DiscordLoginView.swift", &[
        // The keyboard opens only when a field is tapped.
        text(
            r"focusedField = [.]identifier\n",
            r"
",
        ),
        text(r"focusedField = identifier[.]isEmpty \? [.]identifier : [.]password", "focusedField = nil"),
        text(
            r"(        [.]task\(id: onboardingStep == nil\) [{])",
            r"        .scrollBounceBehavior(.basedOnSize)
\g<1>",
        ),
        // Sign-in is always dark; only the theme step follows the chosen appearance.
        text(
            r"(        [.]task\(id: onboardingStep == nil\) [{])",
            r"        .preferredColorScheme(onboardingStep == .theme ? nil : .dark)
\g<1>",
        ),
        // The petals fill the screen, not just the area inside its safe insets, where they would end at a visible line.
        text(
            r"[.]frame\(width: geometry[.]size[.]width, height: geometry[.]size[.]height\)\n",
            r".frame(width: geometry.size.width, height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom)
",
        ),
        // Every phone launch shows the intro's Continue; the theme step follows only until it has been set up.
        text(
            r"            case [.]welcome:\n                self[.]onboardingStep = [.]theme\n",
            r"            case .welcome:
                // The phone's welcome goes straight in; theme setup lives in Settings.
                onOnboardingCompleted()
                self.onboardingStep = nil
",
        ),
        // Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        text("SakuraCordThemeStore[.]shared[.]activeTheme", "SakuraCordGradientTheme.defaultTheme"),
        // The offline preview bar floats over the bottom of the scroll view; the card scrolls clear of it.
        text(
            r"([.]padding\([.]vertical, InterfaceScale[.]metric\(42\)\)\n)",
            r"\g<1>                    .padding(.bottom, offlineService == nil ? 0 : InterfaceScale.metric(56))
",
        ),
        // Importing reads the Discord desktop app's local storage, which an iPhone does not have.
        text(
            r#"\n +if onboardingStep == nil, challenge == nil, accountImportState == nil,\n +networkingEnabled, offlineService == nil [{]\n +Button\(\"Import account from Discord\"[^\n]*\n(?: +[^\n]*\n){6} +[}]\n"#,
            r"
",
        ),
        // The macOS window minimum is wider than a phone and pushed every card and the wordmark off screen.
        text(
            r"\n        [.]frame\(minWidth: InterfaceScale[.]metric\(860\), minHeight: InterfaceScale[.]metric\(600\)\)",
            "",
        ),
        text(
            r"[.]padding\([.]horizontal, InterfaceScale[.]metric\(34\)\)",
            ".padding(.horizontal, InterfaceScale.metric(16))",
        ),
        // A phone cannot scan its own screen, so the QR panel only made the card taller than the display.
        text(
            r"\n\n +Rectangle\(\)\n +[.]fill\(Color\(nsColor: [.]separatorColor\)[.]opacity\(0[.]72\)\)\n +[.]frame\(width: 1, height: InterfaceScale[.]metric\(300\)\)\n\n +DiscordRemoteAuthPanel\(\n +state: remoteAuthState,\n +retry: restartRemoteAuth\n +\)\n +[.]frame\(width: InterfaceScale[.]metric\(236\)\)",
            "",
        ),
        // The sign-in form and its QR code stack instead of sitting side by side.
        text(
            r"HStack\(alignment: [.]center, spacing: InterfaceScale[.]metric\(32\)\) [{](\n\s+VStack\(alignment: [.]leading, spacing: InterfaceScale[.]metric\(22\)\) [{]\n\s+DiscordLoginHeader)",
            r"VStack(spacing: InterfaceScale.metric(24)) {\g<1>",
        ),
        text(
            r"[.]frame\(width: InterfaceScale[.]metric\(390\), alignment: [.]leading\)",
            ".frame(maxWidth: .infinity, alignment: .leading)",
        ),
        text(r"[.]frame\(width: 1, height: InterfaceScale[.]metric\(300\)\)", ".frame(height: 1)"),
    ]),
    ("SakuraCordWelcomeMetalView.swift", &[
        text(
            r"try device[.]makeDefaultLibrary\(bundle: [.]module\)",
            "try device.makeLibrary(source: SakuraMetalSources.welcomePetals, options: nil)",
        ),
    ]),
    ("SettingsSidebar.swift", &[
        // The empty state sits on the same translucent card as the other rows, not the list's blank white one.
        with(r"( +[.]foregroundStyle\([.]secondary\)\n)( +\} else \{\n +ForEach\(state[.]searchResults\))", |m| format!("{}{}{}", &m[1], m[1].replace(".foregroundStyle(.secondary)", ".padSettingsRow()"), &m[2])),
        text(
            r"(?s)ForEach\(SettingsSidebarGroupID[.]allCases.*?(?=\n                [}] else [{])",
            r"ForEach(PadSettingsLayout.sections(of: state.catalog), id: \.pages.first?.id) { group in
                        Section(group.title) {
                            ForEach(group.pages) { page in
                                SettingsSidebarPageRow(page: page, isSelected: state.selectedPage == page.id)
                            }
                        }
                    }",
        ),
        // A phone row is a white glyph on a tinted rounded square with a disclosure chevron, like a system Settings row.
        text(
            r"([.]labelStyle\(SettingsSidebarLabelStyle\(isSelected: isSelected\)\))",
            r"\g<1>
            .tint(page.id.padSettingsTint)",
        ),
        text(
            r"            configuration[.]icon\n                [.]symbolVariant\([.]fill\)\n                [.]foregroundStyle\(\n                    isSelected [?] Color[.]primary : SakuraCordAccentColor[.]color\n                \)\n                [.]frame\(width: InterfaceScale[.]metric\(16\)\)\n            configuration[.]title\n",
            r#"            if UIDevice.current.userInterfaceIdiom == .phone {
                configuration.icon
                    .symbolVariant(.fill)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.tint, in: .rect(cornerRadius: 7, style: .continuous))
                configuration.title
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            } else {
                configuration.icon
                    .symbolVariant(.fill)
                    .foregroundStyle(isSelected ? Color.primary : SakuraCordAccentColor.color)
                    .frame(width: InterfaceScale.metric(16))
                configuration.title
            }
"#,
        ),
        // The account card is the page's main entry, so it is larger than the rows below it.
        text(
            r"size: InterfaceScale[.]metric\(28\),\n( +)// Reuse the current profile",
            r"size: InterfaceScale.metric(56),
\g<1>// Reuse the current profile",
        ),
        text(r"(Text\(account[.]resolvedDisplayName\)\n +[.]font\()[.]interface\([.]headline\)", r"\g<1>.interface(.title3)"),
        text(
            r#"(Text\("Manage Account", bundle: #bundle\)\n +[.]font\()[.]interface\([.]caption\)"#,
            r"\g<1>.interface(.subheadline)",
        ),
        // The account card opens a page too, so it carries the same chevron.
        text(
            r"(            [.]lineLimit\(1\)\n)(        [}]\n        [.]padding[(][.]vertical)",
            r#"\g<1>            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
\g<2>"#,
        ),
        text(
            r"[.]padding[(][.]vertical, InterfaceScale[.]metric\(2\)[)]\n( +[.]accessibilityElement\(children: [.]combine\)\n +\}\n\}\n\nprivate struct SettingsSidebarLabelStyle)",
            r".padding(.vertical, InterfaceScale.metric(10))
\g<1>",
        ),
        text(r"(\n +[.]tag\((?:SettingsPageID[.]myAccount|page[.]id)\))", r"\g<1>.padSettingsRow()"),
        // A preselected page would open its detail and hide the page list on a phone, so none is selected until one is tapped.
        text(
            r"List\(selection: [$]selection\) [{]",
            "List(selection: Binding<SettingsPageID?>(get: { hasChosen ? selection : nil }, set: { hasChosen = $0 != nil || UIDevice.current.userInterfaceIdiom != .phone; if let value = $0 { selection = value } })) {",
        ),
        // A search result opens its page too; without this the page list stays up, since only a tapped row counted as a choice.
        text(
            "onResultActivated: onSearchResultActivated",
            "onResultActivated: { hasChosen = true; onSearchResultActivated() }",
        ),
        // Popping back leaves the old row selected, which would swallow a second tap on it.
        text(
            r"            [.]listStyle[(][.]sidebar[)]\n",
            r"            .onAppear { hasChosen = false }
            .padSettingsSidebarChrome()
",
        ),
        text(
            r"(    @State private var selection: SettingsPageID = [.]myAccount\n)",
            r"\g<1>    @State private var hasChosen = UIDevice.current.userInterfaceIdiom != .phone
",
        ),
        text(
            r##"Label\(page[.]title, systemImage: page[.]systemImage\)\n +[.]lineLimit\(1\)"##,
            r##"Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(page.title)
                if let subtitle = PadSettingsLayout.subtitle(page.id) {
                    Text(subtitle).font(.interface(.caption)).foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: page.systemImage)
        }
            .lineLimit(1)"##,
        ),
    ]),
    ("ProfileRichTextView.swift", &[
        text(r"(?<![\w.])tracking\b|(?<=self[.])tracking\b", "ownTrackingArea"),
    ]),
    ("NativeTimelineSendTransition.swift", &[
        text(r"((?:[lL]ayer|Canvas[.]layer)[?]?[.]contents = )(?!nil)([^\n]+)", r"\g<1>nsLayerContents(\g<2>)"),
        // The overlay's layers are top-down on iOS, so the bubble's bottom is maxY, not minY, and the tail path
        // needs no flip. Without this the tail flew in at the bubble's top and jumped down when the row took over (#144).
        text(
            "tailLayer[.]position = CGPoint[(]x: target[.]maxX, y: target[.]minY[)]",
            "tailLayer.position = CGPoint(x: target.maxX, y: target.maxY)",
        ),
        text(
            "offset: CGPoint[(]x: field[.]maxX - target[.]maxX, y: field[.]minY - target[.]minY[)]",
            "offset: CGPoint(x: field.maxX - target.maxX, y: field.maxY - target.maxY)",
        ),
        text(
            r"\n *path[.]transform[(]using: AffineTransform[(]scaleByX: 1, byY: -1[)][)]\n",
            r"
",
        ),
        text(r"let root = CALayer\(\)", "let root = layer"),
        text(r"(?m)^\s*layer = root\n", ""),
        // Glass reply bubbles sit beneath the canvas, so its glide does not carry them.
        text(
            r"(?m)^( +)layer[.]add[(]animation, forKey: transcriptGlide[.]key[)]\n",
            r"\g<0>\g<1>glideReplyGlass(animation, forKey: transcriptGlide.key)
",
        ),
        text(
            r"(?m)^( +)layer[?]?[.]removeAnimation[(]forKey: glide[.]key[)]\n",
            r"\g<0>\g<1>PadReplyGlass.layer(for: self).removeAnimation(forKey: glide.key)
",
        ),
    ]),
    ("NativeTimelineReactionTransition.swift", &[
        text(r"(?m)^\s*layer = CALayer\(\)\n", ""),
    ]),
    ("NativeTimelineTextSpoilerGeometry.swift", &[
        text("= view[.](textStorage|layoutManager|textContainer)(?=[, ])", r"= Optional(view.\g<1>)"),
    ]),
    ("SelectableMessageTextView.swift", &[
        text("[$]0[.]rangeValue", "$0"),
        text("textContainer[?][.](maximumNumberOfLines|lineBreakMode)", r"textContainer__KEEP?.\g<1>"),
    ]),
    ("PickerSearchHeader.swift", &[
        // A phone's search field is a glass capsule, as in the keyboard's own controls.
        text(
            r"(        [.]contentShape[(]Rectangle[(][)][)]\n)",
            r"        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
\g<1>",
        ),
    ]),
    ("EmojiPickerView.swift", &[
        // On a phone the picker fills its bottom sheet instead of sitting in a fixed-size popover.
        text(
            r"[.]frame\(width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric\(420\)\)",
            ".frame(maxWidth: .infinity, maxHeight: .infinity)",
        ),
        // Nine cells of this size overflow a phone-width picker, so the grid takes as many as fit.
        text(
            "static let columns = 9",
            "static var columns: Int { min(9, Int((ChatChromeMetrics.emojiPickerWidth - 72) / 46)) }",
        ),
        // A phone's keyboard waits for a tap on the search field rather than covering the emoji on open.
        text(
            r"(\n {20})searchIsFocused = true(\n {20}await Task[.]yield\(\)\n {20}await model[.]loadDiscordEmojiSettings)",
            r"\g<2>",
        ),
        with(r"(proxy[.]scrollTo\(EmojiDocumentRow[.]headerID\(for: firstSection\), anchor: [.]top\)\n {20}[}]\n {20}await Task[.]yield\(\)\n {20})searchIsFocused = true", |m| m[1].trim_end().to_owned()),
        text(
            r"(            return\n        [}]\n        guard !didAutofocus)( else [{] return [}]\n        requestFirstResponderWhenReady)",
            r"\g<1>, UIDevice.current.userInterfaceIdiom != .phone\g<2>",
        ),
        with(r"(        [.]task [{]\n            await Task[.]yield\(\)\n            )isFocused = true", |m| m[1].trim_end().to_owned()),
        text(
            r"(focusRequestIsScheduled = true\s*)Task [{] @MainActor \[weak self\] in",
            r"\g<1>Task<Void, Never> { @MainActor [weak self] in",
        ),
    ]),
    ("GIFPickerNativeGrid.swift", &[
        text(r"max\(contentSize[.](width|height), layoutSize", r"max(nsContentSize.\g<1>, layoutSize"),
        text(r"((?:[lL]ayer|Canvas[.]layer)[?]?[.]contents = )(?!nil)([^\n]+)", r"\g<1>nsLayerContents(\g<2>)"),
    ]),
    ("AnimatedRemoteImage.swift", &[
        // With Metal acceleration on, every animation plays from the frame timer and draws its frames through Metal.
        text(
            r"(usesBoundedPlayback = image[.]frames[.]count > 1) && image[.]estimatedByteCount > 2 [*] 1_024 [*] 1_024\n( +)(&& image[.]frames[.]allSatisfy[(]CompressedAnimatedFrame[.]canReconstruct[)])",
            r"\g<1> && (metalFeature.isEnabled
\g<2>|| image.estimatedByteCount > 2 * 1_024 * 1_024 \g<3>)",
        ),
        text(
            r"layer[.]contents = index[.]map [{] CompressedAnimatedFrame[.]transientImage[(]image[.]frames\[[$]0\][)] [}]",
            "present(index, of: image, on: layer)",
        ),
        text(
            r"(    private let frameTicker = NativeTimelineDisplayLinkTicker[(][)]\n)",
            r"\g<1>    private var metalView: MetalFrameView?
    var metalFeature = MetalFeature.animatedMedia {
        didSet {
            guard metalFeature != oldValue, let image = displayedImage, let preference = displayedAnimationPreference else { return }
            installAnimation(for: image, isLooping: preference.isLooping)
            applyPlaybackState(force: true)
        }
    }

    /// Draws a bounded-playback frame through Metal, or on the layer while acceleration is off.
    private func present(_ index: Int?, of image: DecodedAnimatedImage, on layer: CALayer) {
        guard metalFeature.isEnabled, let index else {
            metalView?.removeFromSuperview()
            metalView = nil
            layer.contents = nsLayerContents(index.map { CompressedAnimatedFrame.transientImage(image.frames[$0]) })
            return
        }
        if metalView == nil {
            let view = MetalFrameView(frame: bounds)
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
            metalView = view
        }
        layer.contents = nil
        metalView?.show(image, index: index, fills: displayedContentMode == .fill)
    }
",
        ),
        text(
            r"(    func updateNSView[(]_ view: AnimatedImageCanvas, context: Context[)] [{]\n)",
            r"\g<1>        view.metalFeature = context.environment.metalFeature
",
        ),
        text(r"((?:[lL]ayer|Canvas[.]layer)[?]?[.]contents = )(?!nil)([^\n]+)", r"\g<1>nsLayerContents(\g<2>)"),
        text("var contentMode: ContentMode = [.]fit [{]", "var nsContentMode: ContentMode = .fit {"),
        text("view[.]contentMode = contentMode", "view.nsContentMode = contentMode"),
        text("(?m)^( +)contentMode == [.]fill [?]", r"\g<1>nsContentMode == .fill ?"),
    ]),
    ("ProfileEffectOverlay.swift", &[
        text(
            r"(        [.]clipped[(][)]\n        [.]allowsHitTesting[(]false[)]\n)",
            r"\g<1>        .environment(\.metalFeature, .profileEffects)
",
        ),
    ]),
];
