#!/usr/bin/env python3
"""Generates iOS/Sources/SakuraCord/Generated from the macOS app's sources.

The iPad build compiles the real macOS app. Sources/AppKit implements the AppKit
API on UIKit; this script handles the few differences that are pure syntax, and
iOS/Overrides/<relative path> replaces a macOS file outright where the platforms
genuinely differ. Files are only rewritten when their content changes, so
incremental builds stay incremental.
"""
import pathlib
import re

IPAD = pathlib.Path(__file__).resolve().parent.parent
MAC = IPAD.parent / "macOS/Sources/SakuraCord"
OUT = IPAD / "Sources/SakuraCord/Generated"
OVERRIDES = IPAD / "Overrides"
FOLDERS = ["App", "Models", "Services", "Support", "Views"]

# UIKit declares these non-optional; AppKit declares them optional.
NON_OPTIONAL = r"layer|textStorage|layoutManager|textContainer"
REMOVED_IMPORTS = re.compile(r"^(@preconcurrency )?import (Sparkle|ServiceManagement)\n", re.M)
RULES = [
    # Every drawn corner follows its container's curve, never tighter than the Mac's radius.
    (re.compile(r"\bRoundedRectangle\(cornerRadius: (?!(?:[^\n]*\n){0,2}[^\n]*[.]strokeBorder)"), "ConcentricRectangle.curve("),
    (re.compile(r"containerShape\(ConcentricRectangle[.]curve\("), "containerShape(RoundedRectangle(cornerRadius: "),
    # Declared as a RoundedRectangle, which a container shape or typed property requires.
    (re.compile(r"(: RoundedRectangle [{] )ConcentricRectangle[.]curve\("), lambda m: m.group(1) + "RoundedRectangle(cornerRadius: "),
    (re.compile(r"\b(\w*[sS]croll(?:View)?[?]?)[.]contentSize\b"), lambda m: f"{m.group(1)}.nsContentSize"),
    (re.compile(r"\bproposal[.](width|height) *[?][?]"), lambda m: f"proposal.finite{m.group(1).capitalize()} ??"),
    (re.compile(r"\bCTLineCreateWithAttributedString\("), "AKCTLineCreate("),
    (re.compile(r"\bCTFramesetterCreateWithAttributedString\("), "AKCTFramesetterCreate("),
    (re.compile(r"\bCTTypesetterCreateWithAttributedString\("), "AKCTTypesetterCreate("),
    (re.compile(r"[.]applying\(\s*(?:NSImage[.]SymbolConfiguration|[.]init)\(\s*paletteColors:\s*"), ".ak_applying(NSImage.SymbolConfiguration.ak_palette("),
    (re.compile(r"(?:NSImage[.]SymbolConfiguration|[.]init)\(\s*paletteColors:\s*"), "NSImage.SymbolConfiguration.ak_palette("),
    (re.compile(r"^(@preconcurrency )?import AppKit$", re.M), "import AppKitShim"),
    (re.compile(r"\bAppKit[.]"), "AppKitShim."),
    (re.compile(r"\[[.]withSecurityScope[^\]]*\]"), "[]"),
    (re.compile(rf"\b({NON_OPTIONAL})\?(?=[.\[])"), r"\1"),
    (re.compile(r"\.selectedRange\(\)"), ".nsSelectedRange()"),
    (re.compile(r"\.nextResponder"), ".next"),
    (re.compile(r"(?<![.\w])nextResponder\b"), "next"),
    (re.compile(r"\brenderer[.]nsImage\b"), "renderer.uiImage"),
    (re.compile(r"guard let (\w+) = NSApp else [{] return (?:nil )?[}]"), lambda m: f"let {m.group(1)}: NSApplication = NSApp"),
    (re.compile(r"[.]identifier[?][.]rawValue\b"), ".identifier"),
    (re.compile(r"[.]window[?][.]screen[?][.]"), ".window?.screen."),
    (re.compile(r"(let screen = )(\w+[.]screen)(?=\s*(?:,|else\b|\{))"), lambda m: f"{m.group(1)}Optional({m.group(2)})"),
    (re.compile(r"override var wantsUpdateLayer"), "var wantsUpdateLayer"),
    (re.compile(r"(\blet \w+ = )(\w+[.]layer)(?=\s*(?:,|else\b|\{))"), lambda m: f"{m.group(1)}Optional({m.group(2)})"),
    (re.compile(r"(?<![A-Za-z_.])(textContainerInset)(?![A-Za-z_])"), "nsTextContainerInset"),
    (re.compile(r"[.]textContainerInset(?![A-Za-z_])"), ".nsTextContainerInset"),
    (re.compile(r"(?<![A-Za-z_])((?:[a-zA-Z]*[tT]extView|[a-zA-Z]*[Ff]ield|search)[?]?)[.]delegate(?![A-Za-z_])"), lambda m: m.group(1) + ".nsDelegate"),
    (re.compile(r"\[[.]withSecurityScope\]"), "[]"),
    (re.compile(r"(bookmarkData[(]\s*options: )[.]withSecurityScope"), lambda m: m.group(1) + "[]"),
    (re.compile(r"[.]withSecurityScope"), ".withoutUI"),
    (re.compile(r"((?:guard|if|,)\s+let )(textStorage|layoutManager|textContainer|layer)(?=\s*(?:,|else\b|\{))"), lambda m: f"{m.group(1)}{m.group(2)} = Optional({m.group(2)})"),
    (re.compile(r"((?:guard|if|,)\s+let \w+ = )(\w*[tT]extView\.(?:textStorage|layoutManager|textContainer))(?=\s*(?:,|else\b|\{|$))", re.M), lambda m: f"{m.group(1)}Optional({m.group(2)})"),
    (re.compile(r"override (func (?:draggingEntered|draggingUpdated|draggingExited|draggingEnded|prepareForDragOperation|performDragOperation|concludeDragOperation|wantsPeriodicDraggingUpdates|resize\(withOldSuperviewSize oldSize: NSSize\)\s*(?=[{])|__none__)\()"), lambda m: m.group(1)),
    (re.compile(r"(@Entry var \w+: [^=\n]+\?)[ ]*$", re.M), lambda m: m.group(1) + " = nil"),
    (re.compile(r"(?<![.\w])selectedRange\(\)"), "nsSelectedRange()"),
    (re.compile(r"^import PhotosUI$", re.M), "import PhotosUI\nimport _PhotosUI_SwiftUI"),
    (re.compile(r"^import AVKit$", re.M), "import AVKit\nimport _AVKit_SwiftUI"),
    (re.compile(r"^import Translation$", re.M), "import Translation\nimport _Translation_SwiftUI"),
    (re.compile(r"(coordinator(?: _)?: )\(\)"), lambda m: m.group(1) + "Coordinator"),
    (re.compile(r"\\.openSettings\b"), lambda m: "\\.nsOpenSettings"),
    (re.compile(r"(?<![.\w])ContentMode\b"), "SwiftUI.ContentMode"),
    (re.compile(r"[.]screen[?][.]visibleFrame"), ".screen.visibleFrame"),
    (re.compile(r"selectedValue[.]rangeValue"), "selectedValue"),
    (re.compile(r"override func (view(?:Did|Will)(?:Appear|Disappear))\(\)"), lambda m: f"override func {m.group(1)}(_ animated: Bool)"),
    (re.compile(r"super[.](view(?:Did|Will)(?:Appear|Disappear))\(\)"), lambda m: f"super.{m.group(1)}(animated)"),
    (re.compile(r"override func viewDidLayout\(\)"), "override func viewDidLayoutSubviews()"),
    (re.compile(r"super[.]viewDidLayout\(\)"), "super.viewDidLayoutSubviews()"),
    (re.compile(r"guard let copy = event[.]cgEvent.*?return NSEvent\(cgEvent: copy\) [?][?] event", re.S), "return event"),
    (re.compile(r"[.]toggleStyle\([.]checkbox\)"), ".toggleStyle(NSCheckboxToggleStyle())"),
    (re.compile(r"override func (accessibility[A-Z]\w*|isAccessibilityElement)\("), lambda m: f"func nsa_{m.group(1)}("),
    (re.compile(r"super[.]accessibilityChildren\(\)"), "Optional<[Any]>.none"),
    (re.compile(r"super[.]accessibilityPerformPress\(\)"), "false"),
    (re.compile(r"[.](accessibility(?:Children|Frame|PerformPress|ActionNames|IsIgnored|VisibleRows|Value|Rows|Role|Label|CustomActions|Parent|Help|Title|Identifier)|isAccessibilityElement)\(\)"), lambda m: f".nsa_{m.group(1)}()"),
    (re.compile(r"(?<![\w.])(accessibility(?:Children|Frame|PerformPress|ActionNames|IsIgnored|VisibleRows|Value|Rows|Role|Label|CustomActions|Parent|Help|Title|Identifier)|isAccessibilityElement)\(\)"), lambda m: f"nsa_{m.group(1)}()"),
    (re.compile(r"override var isOpaque: Bool [{] (\w+) [}]"), lambda m: f"override var isOpaque: Bool {{ get {{ {m.group(1)} }} set {{}} }}"),
    (re.compile(r"let (\w+) = NSImage\(size: ([^\n]+)\)\s*\1[.]addRepresentation\((\w+)\)(?!\s*\1[.]alignmentRect)"), lambda m: f"let {m.group(1)} = NSImage(representation: {m.group(3)}, size: {m.group(2)})"),
    (re.compile(r"\bNSValue\(size:"), "NSValue(cgSize:"),
    (re.compile(r"\bNSValue\(point:"), "NSValue(cgPoint:"),
    (re.compile(r"playerLayer[.]autoresizingMask = \[.*?\]", re.S), "_ = ()"),
    (re.compile(r"[.]withSymbolicTraits\("), ".nsWithSymbolicTraits("),
    (re.compile(r"progressIndicator[.]style = "), "progressIndicator.nsStyle = "),
    (re.compile(r"[.]buttonStyle\([.]link\)"), ".buttonStyle(NSLinkButtonStyle())"),
    (re.compile(r"(_ control: )NSControl(,\s*textView:)"), lambda m: f"{m.group(1)}UIControl{m.group(2)}"),
    (re.compile(r"NSTextContainer\(\s*containerSize:"), "NSTextContainer(size:"),
    (re.compile(r"(?<!Metrics)[.]containerSize\b"), ".size"),
    (re.compile(r"for: [.]windowToolbar"), "for: .navigationBar"),
    (re.compile(r"[.]gesture\(WindowDragGesture\(\)\)"), ""),
    (re.compile(r"let image = NSImage\(size: (NSSize\([^)]*\))\)\s*image[.]lockFocus\(\)"), lambda m: f"let image = NSImage(size: {m.group(1)}, flipped: true) {{ _ in"),
    (re.compile(r"image[.]unlockFocus\(\)"), "return true }"),
    (re.compile(r"image[.]size = (NSSize\([^)]*\))\s*return image"), lambda m: f"return image.ak_resized(to: {m.group(1)})"),
    (re.compile(r"\s*[.]windowResizeBehavior\([.]\w+\)"), ""),
    (re.compile(r"window[.]toolbarStyle = [.]\w+"), "_ = window"),
    (re.compile(r"private func centerWindow\(\) [{].*?\n        [}]\n", re.S), "private func centerWindow() {}\n"),
    (re.compile(r"_ = textSystemPrewarmer[.]textContentStorage"), "_ = textSystemPrewarmer.textStorage"),
    (re.compile(r"for: [.]window\)"), "for: .navigation)"),
    (re.compile(r"\bNSFont[.]systemFontSize"), "NSFont.macSystemFontSize"),
    (re.compile(r"\bNSFont[.]smallSystemFontSize"), "NSFont.macSmallSystemFontSize"),
    (re.compile(r"field[.]isEditable = (\w+)"), lambda m: f"field.isEnabled = {m.group(1)}"),
    (re.compile(r"keyWindow[?][.]screen[?][.]"), "keyWindow?.screen."),
    (re.compile(r"path[.]transform\(using: AffineTransform\(scaleByX: 1, byY: -1\)\)"), "path.apply(CGAffineTransform(scaleX: 1, y: -1))"),
    (re.compile(r"let rasterized = NSImage\(size: size\)\s*rasterized[.]addRepresentation\(representation\)\s*rasterized[.]alignmentRect = image[.]alignmentRect"), "let rasterized = NSImage(representation: representation, size: size)"),
    (re.compile(r"[.]pickerStyle\([.]radioGroup\)"), ".pickerStyle(.segmented)"),
    (re.compile(r"\s*[.]horizontalRadioGroupLayout\(\)"), ""),
    (re.compile(r"\s*[.]collapsible\(false\)"), ""),
    (re.compile(r'Image\("(discord|thread|github)", bundle: [.]module\)'), lambda m: f'SakuraCordSystemSymbol.bundledImage("{m.group(1)}")'),
    (re.compile(r'Image\("gif[.]square", bundle: [.]module\)'), 'SakuraCordSystemSymbol.bundledImage("gif_square")'),
    # Below the menu's button: these anchors are flipped here and not on macOS.
    (re.compile(r"at: NSPoint\(x: 0, y: -4\), in: (\w+)\)"), lambda m: f"at: NSPoint(x: 0, y: {m.group(1)}.bounds.maxY + 4), in: {m.group(1)})"),
    (re.compile(r"NSFont\.preferredFont\("), "NSFont.macPreferredFont("),
]


# UIView already has a `contentMode`; this view's own property means SwiftUI's.
PAD_CONNECTED_LAYOUT = """    // The buttons sit inside the box, so each one's corner is the box's radius less the padding around it:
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
"""

PAD_COMPOSER_LEADING_METHOD = '    /// A phone\'s + button is a native menu, which UIKit grows out of the button itself.\n    @ViewBuilder private func padComposerLeading(appearance: ComposerBarAppearance) -> some View {\n        if case .idle = voiceMessage.phase, hasComposerActions, !hasActiveCommand, voiceMessage.canPreview {\n            Menu {\n                if canAddAttachments {\n                    Button("Select from Photos", systemImage: "photo.on.rectangle") { showPhotosPicker = true }\n                    if PadCameraCapture.isAvailable { Button("Take Photo", systemImage: "camera") { showCamera = true } }\n                    Button("Upload a File", systemImage: "doc.badge.plus") { showFileImporter = true }\n                }\n                if canCreateThread {\n                    Button { model.beginThreadCreation() } label: {\n                        Label { Text("Create Thread") } icon: { SakuraCordSystemSymbol.swiftUIImage(named: SakuraCordSystemSymbol.thread) }\n                    }\n                }\n                if canCreatePoll { Button("Create a Poll", systemImage: "chart.bar.xaxis") { showPollCreator = true } }\n                if !isCreatingThread, activeConversationID != nil {\n                    Button("Schedule Message", systemImage: "clock") { showScheduler = true }\n                }\n                ComposerTranslateDraftRow(model: model, destination: conversation) {}\n            } label: {\n                ComposerActionButton(\n                    icon: Image(systemName: leadingSymbol), help: leadingHelp, iconSize: 19, iconWeight: .regular,\n                    showsHoverBackground: appearance == .legacy, appearance: appearance, action: nil\n                )\n                // Without a preview shape the menu lifts the whole bar glass, which then vanishes behind it.\n                .contentShape(.contextMenuPreview, Circle())\n            }\n            .menuIndicator(.hidden)\n            .buttonStyle(.plain)\n        } else {\n            composerLeadingButton(appearance: appearance)\n        }\n    }\n\n'

GLASS_BUBBLE = '''    private static func glassBubble(_ frame: CGRect, shadow: Bool) {
        // A canvas cannot host live glass, so the timeline puts a real glass view under this frame instead.
        PadReplyGlass.record(frame)
    }

'''

FILE_RULES = {
    "MediaSaveMenu.swift": [
        (re.compile(r"(    let saveToDefaultFolder: [(][)] -> Void\n)"), r"\g<1>    var saveToPhotos: (() -> Void)?\n"),
        (re.compile(r"(        menu[.]addItem\(folderItem\)\n)"),
         lambda m: m.group(1) + "        if let saveToPhotos = actions.saveToPhotos {\n            menu.addItem(actionItem(\"Save to Photos\", systemImage: \"photo.on.rectangle\", action: saveToPhotos))\n        }\n"),
    ],
    "SettingsCatalog+Interface.swift": [
        (re.compile(r"        control\(\n            [.]replyShadow, page: [.]interface, section: [.]interfaceMessages,\n.*?\n        \),\n", re.S), ""),
    ],
    "InterfaceSettingsServices.swift": [
        # The glass shadow is a reply style of its own, not a toggle that only works with the glass style.
        (re.compile(r"    case glass\n    case adaptive\n"), "    case glass\n    case glassShadow\n    case adaptive\n"),
        (re.compile(r"(        case [.]glass: LocalizedStringResource\(\"Glass bubble\", bundle: #bundle\)\n)"),
         lambda m: m.group(1) + "        case .glassShadow: LocalizedStringResource(\"Glass bubble with shadow\", bundle: #bundle)\n"),
        (re.compile(r"    var replyShadow = false\n"), ""),
        (re.compile(r"        value[.]replyShadow = boolValue\([.]replyShadow\) \?\? false\n"),
         "        // The shadow used to be a toggle on the glass style.\n        if boolValue(.replyShadow) == true, value.replyStyle == .glass { value.replyStyle = .glassShadow }\n"),
        (re.compile(r"preferences[.]set\([.]bool\(value[.]replyShadow\), for: [.]replyShadow\)"), "preferences.set(.bool(false), for: .replyShadow)"),
    ],
    # A phone has far less spare storage than a Mac, so the media cache is capped at 1 GB by default
    # and the picker offers 1 GB; the cache already evicts its oldest files once it reaches the cap.
    "StorageDownloadsSettingsServices.swift": [
        (re.compile(r"(    case megabytes512 = 536_870_912\n)"),
         lambda m: m.group(1) + "    case gigabytes1 = 1_073_741_824\n"),
        (re.compile(r"localStorageLimit: [.]gigabytes2,"), "localStorageLimit: .gigabytes1,"),
    ],
    "SettingsPreferenceStore.swift": [
        (re.compile(r"defaultValue: [.]integer\(2_147_483_648\)"), "defaultValue: .integer(1_073_741_824)"),
        # The phone keyboard hides its Recommended bar while autocorrect is off.
        (re.compile(r"(id: [.](?:spellCheck|automaticCorrection),\n.*?\n.*?\n\s+defaultValue: )[.]bool\(false\)"), r"\g<1>.bool(true)"),
    ],
    "SharedMediaDataLoader.swift": [
        (re.compile(r"defaultRemoteDiskCostLimit: Int64 = 2 [*] 1024"), "defaultRemoteDiskCostLimit: Int64 = 1024"),
    ],
    # A phone has no clicks or sounds to confirm a press, so muting and deafening tap the Taptic Engine.
    "AppModelVoice.swift": [
        (re.compile(r"(    private func setVoiceMuteAndDeafen[(]muted: Bool, deafened: Bool, sound: AppSoundEffect[)] async [{]\n)"),
         lambda m: m.group(1) + "        UIImpactFeedbackGenerator(style: .medium).impactOccurred()\n"),
        # A tap on the island runs this with the app in the background, where the cue would start a second audio engine beside the call's.
        (re.compile(r"(        if activeVoiceChannel != nil, voiceVideoPreferences[.]playsFeedbackSounds)( [{]\n            soundPlayer[.]play[(]sound[)])"),
         lambda m: m.group(1) + ", UIApplication.shared.applicationState == .active" + m.group(2)),
    ],
    # The send button lifts a draft out of the composer; a light tap confirms the server accepted it,
    # and Siri learns who was written to. The channel is read first, since the user may have moved on by then.
    "AppModelOutgoing.swift": [
        (re.compile(r"(        await submitComposerMessage[(]attachments: attachments[)][.]serverConfirmation[(][)])\n"),
         lambda m: "        let channelID = selectedChannelID\n        let confirmed = " + m.group(1).strip().replace("await ", "await ", 1) + "\n        if confirmed {\n            UIImpactFeedbackGenerator(style: .light).impactOccurred()\n            donateSend(in: channelID)\n        }\n        return confirmed\n"),
    ],
    # The list's pointer monitor takes the whole touch so taps reach rows above the
    # composer's hit-test bounds; a finger dragging it scrolls the list instead.
    # shortcut: no deceleration after the finger lifts; hand drags to UIScrollView if that matters.
    "NativePickerDocument.swift": [
        (re.compile(r"(    private var pressedRowID: String[?]\n)"),
         lambda m: m.group(1) + "    private var touchDrag: (start: CGPoint, last: CGPoint, moved: Bool)?\n"),
        (re.compile(r"[.]rightMouseUp, [.]scrollWheel[]]"), ".rightMouseUp, .scrollWheel, .leftMouseDragged]"),
        (re.compile(r"(                if event[.]type == [.]leftMouseUp, self[.]releasePress)"),
         lambda m: """                if event.type == .leftMouseDragged, var drag = self.touchDrag {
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
""" + m.group(1)),
        (re.compile(r"(                guard inside else [{] return false [}]\n)"),
         lambda m: m.group(1) + "                if event.type == .leftMouseDown { self.touchDrag = (event.locationInWindow, event.locationInWindow, false) }\n"),
    ],
    # The port credits the projects it is built on: its own repository and each one it came from.
    "AboutSettingsServices.swift": [
        (re.compile(r'(    case source = "https://github[.]com/SakuraCordApp/SakuraCord"\n)'),
         lambda m: m.group(1) + '    case iPadPort = "https://github.com/woofbrush/SakuraCord-iPad"\n'
         '    case iOSPort = "https://github.com/Therewasnta12/SakuraCord-iOS"\n'),
        (re.compile(r'case [.]source: LocalizedStringResource[(]"Source", bundle: #bundle[)]'),
         'case .source: LocalizedStringResource("Original Project", bundle: #bundle)\n'
         '        case .iPadPort: LocalizedStringResource("iPadOS Port", bundle: #bundle)\n'
         '        case .iOSPort: LocalizedStringResource("This Port", bundle: #bundle)'),
        (re.compile(r"case [.]source: [.]aboutSource"), "case .source, .iPadPort, .iOSPort: .aboutSource"),
    ],
    "AboutSettingsPage.swift": [
        (re.compile(r"    private var projectLinks: some View [{]\n        Section [{]\n            ForEach[(]AboutProjectLink[.]allCases[)] [{] link in"),
         """    @ViewBuilder
    private var projectLinks: some View {
        let sources: [AboutProjectLink] = [.source, .iPadPort, .iOSPort]
        projectLinkSection("External Links", AboutProjectLink.allCases.filter { !sources.contains($0) })
        projectLinkSection("Source", sources)
    }

    private func projectLinkSection(_ header: LocalizedStringKey, _ links: [AboutProjectLink]) -> some View {
        Section {
            ForEach(links) { link in"""),
        (re.compile(r'Text[(]"External Links", bundle: #bundle[)]'), "Text(header, bundle: #bundle)"),
        (re.compile(r'case [.]source:\n(            Image[(]"github")'), lambda m: "case .source, .iPadPort, .iOSPort:\n" + m.group(1)),
        # The logo ships as a loose PNG here, which SwiftUI's named Image does not look up.
        (re.compile(r'Image[(]"SakuraCordAboutLogo", bundle: [.]module[)]'),
         'Image(uiImage: UIImage(named: "SakuraCordAboutLogo", in: .module, compatibleWith: nil)!)'),
    ],
    # On a phone the Apps submenu opens as its own card, so it lists each app with its commands and nothing else.
    "ApplicationCommandAppsMenu.swift": [
        (re.compile(r"if !sections[.]frequent[.]isEmpty [{]"), "if UIDevice.current.userInterfaceIdiom != .phone, !sections.frequent.isEmpty {"),
        (re.compile(r'(\n( +))menu[.]addItem\([.]sectionHeader\(title: "Apps"\)\)'),
         lambda m: m.group(1) + 'if UIDevice.current.userInterfaceIdiom != .phone { menu.addItem(.sectionHeader(title: "Apps")) }'),
    ],
    # The wallpaper is a background of the timeline, so it was only as tall as the space above the keyboard.
    # A screen-tall layer hangs from the timeline's top and runs on beneath the keyboard; its size no longer changes with it either.
    "ChatWallpaperViews.swift": [
        (re.compile(r"(\n        [.]ignoresSafeArea\(\)\n)(        [.]accessibilityHidden\(true\)\n    [}]\n[}]\n\n/// Decoded wallpapers)"),
         lambda m: m.group(1) + "        .frame(height: UIScreen.appBounds.height)\n" + m.group(2)),
        # A background is centred on its view, so a layer taller than a short chat spilled up over a call above it.
        # The layer is the chat's own size, with the screen-tall wallpaper pinned to its top and hanging below.
        (re.compile(r"(    var body: some View [{]\n)(        if let wallpaper = model[.]chatWallpaperSettings[.]resolvedWallpaper[(]for: channelID[)] [{]\n.*?\n        [}]\n)(    [}]\n[}]\n\n/// Fills the space)", re.S),
         lambda m: m.group(1) + "        Color.clear.overlay(alignment: .top) {\n" + m.group(2) + "        }\n" + m.group(3)),
    ],
    # A finger can't grab a 12 pt handle, and a call taller than half the screen leaves too little chat to drag it back from.
    "DirectMessageCallOverlay.swift": [
        (re.compile(r"static var resizeHandleHeight: CGFloat [{] InterfaceScale[.]metric[(]12[)] [}]"),
         "static var resizeHandleHeight: CGFloat { 36 }"),
        (re.compile(r"min[(]Self[.]maximumHeight, roomAboveChat[)]"),
         "min(Self.maximumHeight, roomAboveChat, availableHeight / 2)"),
    ],
    "SoundboardPickerView.swift": [
        (re.compile(r"        [.]frame[(]width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric[(]420[)][)]\n"),
         "        .frame(maxWidth: .infinity, maxHeight: .infinity)\n"),
    ],
    "VoiceControlBar.swift": [
        (re.compile(r"(StableReactionPickerPresenter[(]\n\s+isPresented: )([$]showSoundboard)(,)"),
         lambda m: m.group(1) + "padPopoverBinding(" + m.group(2) + ")" + m.group(3)),
        (re.compile(r"(                    SoundboardPickerView[(]model: model[)]\n\s+[}]\n(\s+)[.]frame[(]maxWidth: [.]infinity, maxHeight: [.]infinity[)]\n)"),
         lambda m: m.group(1) + m.group(2) + ".sheet(isPresented: padSheetBinding($showSoundboard)) { SoundboardPickerView(model: model).presentationDetents([.medium, .belowBar]) }\n"),
        # A phone is too narrow for the whole dock, so its last fallback wraps onto a second row instead of cutting buttons off.
        (re.compile(r"(                controlRow[(]showsTitles: false[)]\n                    [.]fixedSize[(]horizontal: true, vertical: false[)]\n)"),
         lambda m: m.group(1) + "                controlRow(showsTitles: false).padding(.horizontal, InterfaceScale.metric(12))\n"),
        (re.compile(r"(    private func controlRow[(]showsTitles: Bool[)] -> some View [{]\n)        HStack[(]spacing: InterfaceScale[.]metric[(]8[)][)] [{]"),
         lambda m: m.group(1) + "        PadWrapLayout(spacing: InterfaceScale.metric(8)) {"),
        # The tinted glass washes out to grey over bright themes; hanging up stays solid red.
        (re.compile(r"        [.]glassEffect[(]\n            [.]regular[.]tint[(]Color[(]hex: 0xDA373C[)][)][.]interactive[(][)],\n            in: Capsule[(][)]\n        [)]\n        [.]help[(]\"Disconnect\"[)]"),
         lambda m: "        .background(Color(hex: 0xDA373C), in: Capsule())\n        .help(\"Disconnect\")"),
    ],
    "AppModelProfiles.swift": [
        # Member lists open the phone's bottom card too, not the inspector beside the list.
        (re.compile(r"(    func selectMember[(]_ member: Member[)] [{]\n).*?(?<=\n)(    [}]\n)", re.S),
         lambda m: m.group(1) + "        PadLayout.forModel(self).profileRequestID = presentProfile(for: member, in: selectedGuildID, destination: .contextual)\n" + m.group(2)),
        (re.compile(r"(    func showInspectorProfile[(]for user: User[)] [{]\n).*?(?<=\n)(    [}]\n)", re.S),
         lambda m: m.group(1) + "        PadLayout.forModel(self).profileRequestID = showProfile(for: user)\n" + m.group(2)),
        # The phone has one profile surface, the bottom card; the floating expanded profile does not suit it.
        (re.compile(r"(    func expandProfile[(]_ presentation: ProfilePresentationState[)] [{]\n).*?(?<=\n)(    [}]\n)", re.S),
         lambda m: m.group(1) + "        PadLayout.forModel(self).profileRequestID = showProfile(for: presentation.member.user)\n" + m.group(2)),
    ],
    # A read the channel list started while open is this channel's cold page.
    "AppModelHistory.swift": [
        (re.compile(r"(        [}]\n)(        bootstrapHistoryPrefetch[?][.]task[.]cancel[(][)]\n        bootstrapHistoryPrefetch = nil\n        return makeHistoryRequestTask)"),
         lambda m: m.group(1) + "        if let task = padTakePrefetchedHistory(for: channelID, account: account) { return task }\n" + m.group(2)),
    ],
    # A phone has no room for a request's name, time and both decisions on one line, so the decisions go beneath.
    "MessageRequestsView.swift": [
        (re.compile(r"        HStack\(spacing: InterfaceScale[.]metric\(12\)\) [{](\n            Button [{] model[.]navigate\(to: channel[.]id\) [}])"),
         lambda m: "        VStack(alignment: .trailing, spacing: InterfaceScale.metric(8)) {" + m.group(1)),
    ],
    # The canvas repaints new content in place, out of SwiftUI's reach, so a switched list dissolves in itself.
    "NativeMemberListCoordinator.swift": [
        (re.compile(r"(            contentPreparations\[contentIdentity\] = canvas[.]preparationSnapshot\(\)\n)"),
         lambda m: m.group(1) + "            let fade = CATransition()\n            fade.type = .fade\n            fade.duration = 0.22\n            scrollView.layer.add(fade, forKey: \"contentChange\")\n"),
    ],
    "FriendsView.swift": [
        # Focusing on appear made the tab wait for the keyboard to rise before it settled; a phone focuses on tap.
        (re.compile(r"        [.]onAppear [{] focusedField = [.]username [}]\n"),
         "        .onAppear { if UIDevice.current.userInterfaceIdiom != .phone { focusedField = .username } }\n"),
        # A phone shows the person first; their card's Message button opens the chat.
        (re.compile(r"(                guard let row = model[.]friends[.]row\(for: member[.]id\) else [{] return [}]\n)(                if row[.]relationship[.]type == [.]friend [{])"),
         lambda m: m.group(1) + "                if row.relationship.note == nil || model.friends.revealedRequestIDs.contains(row.id) {\n                    return model.padShowProfile(row.user)\n                }\n" + m.group(2)),
        (re.compile(r"(        [.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity\)\n)(        [.]onAppear [{] model[.]loadRelationshipsIfNeeded)"),
         lambda m: m.group(1) + "        .safeAreaInset(edge: .top, spacing: 0) { PadFriendsSectionBar(model: model) }\n        .overlay(alignment: .bottom) { if UIDevice.current.userInterfaceIdiom == .phone { PadEdgeBlur(edge: .bottom).frame(height: 44).ignoresSafeArea(edges: .bottom) } }\n" + m.group(2)),
        # The list insets itself below the toolbar only, so under the phone's section bar its first rows were hidden.
        # It still runs to the screen's bottom edge, where rows blur out instead of being cut above the home indicator.
        (re.compile(r"        [.]ignoresSafeArea\([.]container, edges: [.]top\)\n(        [.]overlay [{]\n            if projection[.]count == 0)"),
         lambda m: "        .ignoresSafeArea(.container, edges: UIDevice.current.userInterfaceIdiom == .phone ? .bottom : [])\n" + m.group(1)),
    ],
    # Interactive glass lights up the whole field under any tap, so the reply header's X flashed the entire composer.
    "ComposerChromeLayout.swift": [
        # Only the default bar follows the screen's corners; legacy keeps its own fixed radius.
        (re.compile(r"in: RoundedRectangle\(cornerRadius: ChatChromeMetrics[.]composerMinimumCornerRadius"),
         "in: RoundedRectangle__KEEP(cornerRadius: ChatChromeMetrics.composerMinimumCornerRadius"),
        (re.compile(r"[.]regular[.]interactive\(\),(\n *in: RoundedRectangle\(cornerRadius: ChatChromeMetrics[.]composerCornerRadius)"), lambda m: ".regular," + m.group(1)),
        # The connected option draws one box around the buttons and the field instead of three separate ones.
        (re.compile(r"(    var body: some View [{]\n)"),
         lambda m: "    @AppStorage(PadComposerStyle.connectedKey) private var connected = false\n\n" + m.group(1)),
        (re.compile(r"(            case [.]defaultStyle:\n)                defaultLayout\n"),
         lambda m: m.group(1) + "                if connected { connectedLayout } else { defaultLayout }\n"),
        (re.compile(r"(    private var legacyLayout: some View [{])"),
         lambda m: PAD_CONNECTED_LAYOUT + "\n" + m.group(1)),
    ],
    # The connected option only applies to the default input bar.
    "InputBarSettingsSection.swift": [
        (re.compile(r"(            [.]settingsControlAnchor\([.]composerBarAppearance, state: state\)\n)"),
         lambda m: m.group(1) + "            if value.composerBarAppearance == .defaultStyle { PadConnectedComposerToggle() }\n"),
    ],
    # With no Form to see through, the empty Changelog and Acknowledgements pages showed the sheet's plain white.
    "AboutDocumentPages.swift": [
        (re.compile(r'(\n        [.]navigationTitle\("(?:Changelog|Third-Party Acknowledgements)"\))'),
         lambda m: m.group(1) + "\n        .containerBackground(for: .navigation) { SakuraCordThemeBackground() }"),
        # The shim's own height fitting runs the same TextKit 1 layout and throws at launch; sizeThatFits below already sizes this view.
        (re.compile(r"(        textView[.]isVerticallyResizable = )true\n"), lambda m: m.group(1) + "false\n"),
        # UITextView's TextKit 1 layout throws when SwiftUI sizes the release notes, so measure the text itself.
        (re.compile(r"        guard let layoutManager = textView[.]layoutManager,\n.*?layoutManager[.]usedRect[(]for: textContainer[)][.]height[)]\n        [)]\n", re.S),
         """        let width = proposal.width ?? 720
        guard width.isFinite, width > 0 else { return nil }
        let height = textView.textStorage.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        ).height
        return CGSize(width: width, height: ceil(height))
"""),
    ],
    # The split view's own background is opaque white; the themed gradient has to be its background.
    "SakuraCordSessionLoadingView.swift": [
        (re.compile(r"(        [}]\n)(        [.]toolbar [{]\n            if !isAccountSwitch)"),
         lambda m: m.group(1) + "        .containerBackground(for: .navigationSplitView) { SakuraCordThemeBackground() }\n" + m.group(2)),
        (re.compile(r"(                max: ChatChromeMetrics[.]serverRailWidth \+ 310\n            \)\n)"),
         lambda m: m.group(1) + "            .containerBackground(for: .navigation) { SakuraCordThemeBackground() }\n"),
        (re.compile(r"(            workspace\n)(                [.]navigationTitle\(\"\"\))"),
         lambda m: m.group(1) + "                .containerBackground(for: .navigation) { SakuraCordThemeBackground() }\n" + m.group(2)),
    ],
    # The page is laid out for a 1180 pt window: a main column beside a 360 pt details column, and a header of
    # large title and labelled buttons. On a phone the columns stack and the header shrinks to fit.
    # A cover that has not loaded left a hole in the grid.
    "ProfileGameWidgetCard.swift": [
        (re.compile(r"(        ProfileWidgetImageView\(url: game\?[.]coverURL, animates: animates, contentMode: [.]fill\)\n)"),
         lambda m: m.group(1) + "            .background { Rectangle().fill(.quaternary).overlay { Image(systemName: \"gamecontroller.fill\").foregroundStyle(.tertiary) } }\n"),
    ],
    "ProfileGameView.swift": [
        # News and similar games answer 404 for a game that has none, which is no failure of the page.
        (re.compile(r"(        DiscordAPIDiagnosticStore[.]shared[.]recordClientFailure[(]error[)]\n)"),
         lambda m: "        if section != \"details\", case .transport(status: 404, requestID: _)? = error as? ChatProviderError { return }\n" + m.group(1)),
        # On a phone the action buttons share the header row with the cover and left the title about 64 pt; they sit
        # in the top corner instead, above the title, which keeps the width beside the cover.
        (re.compile(r"            Spacer\(minLength: InterfaceScale[.]metric\(8\)\)\n(            if !navigation[.]isEmpty [{].*?                [.]disabled\(editor[.]isSaving\)\n)        [}]\n        [.]frame\(height: InterfaceScale[.]metric\(114\)\)\n    [}]\n", re.S),
         lambda m: "            if UIDevice.current.userInterfaceIdiom != .phone {\n                Spacer(minLength: InterfaceScale.metric(8))\n                headerControls\n            }\n        }\n        .frame(height: InterfaceScale.metric(114))\n        .overlay(alignment: .topTrailing) { if UIDevice.current.userInterfaceIdiom == .phone { headerControls } }\n    }\n\n    private var headerControls: some View {\n        HStack(alignment: .top, spacing: InterfaceScale.metric(16)) {\n" + m.group(1) + "        }\n    }\n"),
        (re.compile(r"Spacer\(minLength: InterfaceScale[.]metric\(24\)\)\n( +Text\(game[.]name\))"),
         lambda m: "Spacer(minLength: 30)\n" + m.group(1)),
        (re.compile(r"HStack\(alignment: [.]top, spacing: InterfaceScale[.]metric\(24\)\) [{]\n"),
         "(UIDevice.current.userInterfaceIdiom == .phone ? AnyLayout(VStackLayout(alignment: .leading, spacing: InterfaceScale.metric(24))) : AnyLayout(HStackLayout(alignment: .top, spacing: InterfaceScale.metric(24)))) {\n"),
        (re.compile(r"ProfileGameDetails\(metadata: metadata, open: openLink\)[.]frame\(width: InterfaceScale[.]metric\(360\)\)"),
         "ProfileGameDetails(metadata: metadata, open: openLink).frame(width: nil).frame(maxWidth: .infinity)"),
        (re.compile(r"Text\(game[.]name\)[.]font\([.]interfaceSystem\(size: 32, weight: [.]bold\)\)"),
         "Text(game.name).font(.interfaceSystem(size: 22, weight: .bold)).lineLimit(2)"),
        (re.compile(r"[}] label: [{] Label\(\"Add to Profile\", systemImage: \"plus\"\) [}]"),
         "} label: { if UIDevice.current.userInterfaceIdiom == .phone { Image(systemName: \"plus\").accessibilityLabel(\"Add to Profile\") } else { Label(\"Add to Profile\", systemImage: \"plus\") } }"),
    ],
    # No hover on a phone, so the button's resting tint is its only box; 0.06 vanishes on the pastel popover.
    "ProfileWidgetCollectionButton.swift": [
        (re.compile(r"backgroundOpacity: 0[.]06"), "backgroundOpacity: 0.16"),
        # The profile is a sheet UIKit presents, which a window modal sits behind; the board rises from the bottom like it.
        (re.compile(r"[.]windowModal\((isPresented: [$]showsBoard|item: [$]selectedGame)\)"), r".padProfileSheet(\1)"),
        # The sheet takes its height from its content; the Mac's fixed 640 left a phone's card mostly empty.
        (re.compile(r"[.]windowModalSize\(width: InterfaceScale[.]metric\(420\), height: InterfaceScale[.]metric\(640\)\)"),
         ".windowModalSize(width: InterfaceScale.metric(420), height: nil)"),
    ],
    # Grouped form cells are opaque white, hiding the theme the Settings list lets through.
    "SettingsPageComponents.swift": [
        (re.compile(r"(        Form [{]\n            content)(\n)"), lambda m: m.group(1) + ".padSettingsRow()" + m.group(2)),
    ],
    # A phone's Messages tile opens the conversation list; reopening the last DM would skip it.
    # A phone's side chat covers the whole screen, so opening a voice channel's chat by default hid its call
    # stage and Join button; the chat stays one tap away in the toolbar.
    "AppModelSideConversations.swift": [
        (re.compile(r"if selectedChannel[?][.]kind == [.]voice, let selectedChannelID [{]"),
         "if selectedChannel?.kind == .voice, UIDevice.current.userInterfaceIdiom != .phone, let selectedChannelID {"),
    ],
    "AppModelNavigation.swift": [
        # A server's uncategorized top channel is often a hub or guide, so a channel inside a category comes first.
        (re.compile(r"        return textChannels[.]first[?][.]id [?][?] channels[.]first[?][.]id\n"),
         "        return textChannels.first { $0.categoryID != nil }?.id ?? textChannels.first?.id ?? channels.first?.id\n"),
        (re.compile(r"let keepsFriends = guildID == nil && [(]rememberedDirectMessage == [.]friends \|\| friends[.]isPresented[)]"),
         "let keepsFriends = guildID == nil && true"),
        # With the back-button style a server tile opens that server's channel list rather than a channel;
        # the drawer restores the server's last channel beneath its list.
        (re.compile(r"(        if !keepsFriends), restoredChannelID != nil"),
         lambda m: "        if PadNavigationStyle.opensServersOnList, guildID != nil { selectedChannelID = nil }\n" + m.group(1) + ", !PadNavigationStyle.opensServersOnList || guildID == nil, restoredChannelID != nil"),
        (re.compile(r"(\n            selectedChannelID = preferredChannelID\n)"),
         lambda m: "\n            PadLayout.forModel(self).restoredChannelID = preferredChannelID" + m.group(1)),
    ],
    # A phone shows one column at a time, so a restored conversation has to be brought in front of the list.
    "AppModelBootstrap.swift": [
        (re.compile(r"(\n            selectedChannelID = retainedChannel[.]id\n        [}]\n)"),
         lambda m: m.group(1) + "        if let restoredLaunchChannel, selectedChannelID == restoredLaunchChannel.id {\n            PadLayout.forModel(self).opensRestoredConversation = true\n        }\n"),
    ],
    # The phone port drops the window opacity slider; the blur backdrop it needs is a macOS window feature.
    "AppearanceSettingsPage.swift": [
        (re.compile(r"\n    @Environment\(\\[.]accessibilityReduceTransparency\) private var reduceTransparency"), ""),
        (re.compile(r"\n    private var windowOpacityHelp: String [{].*?\n    [}]\n", re.S), ""),
        (re.compile(r'                LabeledContent\("Window Opacity"\) [{].*?[.]settingsControlAnchor\([.]windowOpacity, state: state\)\n\n', re.S), ""),
        (re.compile(r"theme, appearance, and window opacity to"), "theme and appearance to"),
        # A plain accent picker sits above the theme editor, which no longer owns the accent.
        (re.compile(r"(                GradientThemeEditor[(]\n)"), lambda m: "                PadAccentColorRow()\n\n" + m.group(1)),
        (re.compile(r"(\n        [}]\n        [.]settingsResetConfirmation\()"),
         lambda m: "\n            Section {\n                PadTypingStyleRow()\n            } header: {\n                Text(\"Chat\")\n            }" + m.group(1)),
        (re.compile(r"(\n        [}]\n        [.]settingsResetConfirmation\()"), lambda m: "\n            PadAppIconSection()" + m.group(1)),
    ],
    # The floating dropdown positions itself from scroll and window-resize notifications that never
    # fire on a phone, so it lands wherever the keyboard moved the field. A popover tracks its anchor.
    "SelectionField.swift": [
        # The system popover on a phone is already glass; a backing and a second layer of glass inside it read as an opaque card.
        (re.compile(r"[.]background[(]Color[(]nsColor: [.]windowBackgroundColor[)][.]opacity[(]0[.]78[)], in: ([^\n]*)\)\n( +)[.]glassEffect[(][.]regular, in: "),
         lambda m: f".background(Color.clear, in: {m.group(1)})\n{m.group(2)}.glassEffect(.identity, in: "),
        (re.compile(r"[.]background [{]\n\s+SelectionFieldDropdown[(].*?\n        [}]\n", re.S),
         """.popover(isPresented: Binding(get: { isExpanded }, set: { if !$0 { close(.dismissed) } })) {
            menu(height: resultHeight)
                .disabled(!isEnabled)
                .frame(width: min(UIScreen.appBounds.width - 48, 340), height: resultHeight)
                .presentationCompactAdaptation(.popover)
        }
"""),
    ],
    # Photos lead the attach menu, as the most common thing to send from a phone.
    "GIFPickerView.swift": [
        # On a phone the picker fills its bottom sheet instead of sitting in a fixed-size popover.
        (re.compile(r"[.]frame\(width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric\(420\)\)"),
         ".frame(maxWidth: .infinity, maxHeight: .infinity)"),
        # A phone's keyboard waits for a tap on the search field rather than covering the GIFs on open.
        (re.compile(r"(await Task[.]yield[(][)]\n *)isFocused = true"),
         lambda m: m.group(1).rstrip()),
        # The hairline vanishes against the glass behind it.
        (re.compile(r"\n( +)Divider\(\)\n\n( +if page == [.]landing)"),
         lambda m: f"\n{m.group(1)}Divider().overlay(Color.primary.opacity(0.22))\n\n{m.group(2)}"),
    ],
    "ComposerSlowmodeIndicator.swift": [
        # A phone's send slot sits inside the input pill, so the countdown aligns with the pill's own edge.
        (re.compile(r"(        case [.]defaultStyle:\n)"),
         lambda m: m.group(1) + "            UIDevice.current.userInterfaceIdiom == .phone ? ChatChromeMetrics.composerCornerRadius / 2 :\n"),
    ],
    "ComposerView.swift": [
        # A phone can attach a photo it takes.
        (re.compile(r"(    @State private var showPhotosPicker = false\n)"), lambda m: m.group(1) + "    @State private var showCamera = false\n"),
        (re.compile(r"(        [.]modifier\(ComposerPhotosPicker\(\n.*?\n        \)\)\n)", re.S),
         lambda m: m.group(1) + "        .modifier(PadCameraCapture(model: model, destination: conversation, isPresented: $showCamera))\n"
         + "        .modifier(PadGlassRefresh(isPickerOpen: showPhotosPicker || showCamera))\n"),
        # A phone's + button is a native menu, which UIKit grows out of the button; the popover stays for the other states.
        (re.compile(r"( +)composerLeadingButton[(]appearance: appearance[)]\n( +[.]escapeDismissiblePopover)"),
         lambda m: m.group(1) + "padComposerLeading(appearance: appearance)\n" + m.group(2)),
        (re.compile(r"(    private var composerGIFPicker: some View [{])"),
         lambda m: PAD_COMPOSER_LEADING_METHOD + m.group(1)),
        # A phone's one emoji button opens a panel with GIF and sticker tabs, so those two buttons go.
        (re.compile(r"(    @State private var showEmojiPicker = false\n)"), lambda m: m.group(1) + "    @State private var padMediaTab = PadMediaTab.emoji\n"),
        (re.compile(r"if model[.]supportedCapabilities[.]contains\([.]gifs\), !isCreatingThread [{]\n( *)ComposerIconView\(icon: [.]gif"),
         lambda m: "if model.supportedCapabilities.contains(.gifs), !isCreatingThread, UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(1) + "ComposerIconView(icon: .gif"),
        (re.compile(r"if model[.]supportedCapabilities[.]contains\([.]stickers\), !isCreatingThread [{]\n( *)ComposerIconView\(icon: [.]sticker"),
         lambda m: "if model.supportedCapabilities.contains(.stickers), !isCreatingThread, UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(1) + "ComposerIconView(icon: .sticker"),
        (re.compile(r"( *)composerEmojiPicker\n( *)[}]\n( *)[.]frame\(width: accessoryButtonSize"),
         lambda m: f"{m.group(1)}composerMediaPicker\n{m.group(2)}}}\n{m.group(3)}.frame(width: accessoryButtonSize"),
        (re.compile(r"(    private var composerGIFPicker: some View [{])"),
         lambda m: "    @ViewBuilder private var composerMediaPicker: some View {\n        if UIDevice.current.userInterfaceIdiom == .phone {\n            PadMediaPickerTabs(tab: $padMediaTab, hasGIFs: model.supportedCapabilities.contains(.gifs) && !isCreatingThread, hasStickers: model.supportedCapabilities.contains(.stickers) && !isCreatingThread) {\n                composerEmojiPicker\n            } gifs: {\n                composerGIFPicker\n            } stickers: {\n                composerStickerPicker\n            }\n        } else {\n            composerEmojiPicker\n        }\n    }\n\n" + m.group(1)),
        (re.compile(r"( *)showGIFPicker = false\n( *Task [{] @MainActor in)"), lambda m: f"{m.group(1)}showGIFPicker = false\n{m.group(1)}showEmojiPicker = false\n{m.group(2)}"),
        (re.compile(r"( *)showStickerPicker = false\n( *Task [{] @MainActor in)"), lambda m: f"{m.group(1)}showStickerPicker = false\n{m.group(1)}showEmojiPicker = false\n{m.group(2)}"),
        (re.compile(r"(                                    Button [{]\n                                        showComposerActions = false\n                                        showFileImporter = true\n.*?\n                                    [}]\n)(                                    Button [{]\n                                        showComposerActions = false\n                                        showPhotosPicker = true\n.*?\n                                    [}]\n)", re.S),
         lambda m: m.group(2) + m.group(1)),
        # The GIF picker is a sheet on a phone; the keyboard behind it has nothing to type into until its search is tapped.
        (re.compile(r"([.]onChange\(of: showGIFPicker\) [{] wasPresented, isPresented in\n)"),
         lambda m: m.group(1) + "            if isPresented, UIDevice.current.userInterfaceIdiom == .phone {\n                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)\n            }\n"),
        # The phone's one media panel sits where the keyboard rises, so the keyboard goes while it is open.
        (re.compile(r"([.]onChange\(of: showEmojiPicker\) [{] wasPresented, isPresented in\n)"),
         lambda m: m.group(1) + "            if isPresented, UIDevice.current.userInterfaceIdiom == .phone {\n                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)\n            }\n"),
        # A phone's media panel is a bottom sheet, which keeps its search field above the keyboard on its own.
        (re.compile(r"( *)StableReactionPickerPresenter\(\n( *)isPresented: [$]showEmojiPicker,"),
         lambda m: m.group(1) + "StableReactionPickerPresenter(\n" + m.group(2) + "isPresented: UIDevice.current.userInterfaceIdiom == .phone ? .constant(false) : $showEmojiPicker,"),
        (re.compile(r"( *)(composerMediaPicker\n)( *)[}]\n( *)[.]frame\(width: accessoryButtonSize, height: accessoryButtonSize\)\n"),
         lambda m: m.group(0) + m.group(4) + ".sheet(isPresented: UIDevice.current.userInterfaceIdiom == .phone ? $showEmojiPicker : .constant(false)) {\n" + m.group(4) + "    composerMediaPicker\n" + m.group(4) + "        .presentationDetents([.medium, .belowBar])\n" + m.group(4) + "        .presentationDragIndicator(.visible)\n" + m.group(4) + "}\n"),
    ],
    "NativeTimelineCanvasInteractions.swift": [
        (re.compile(r"(                saveToDefaultFolder: [{] \[weak self\] in\n                    self[?][.]saveMedia\(item, to: [.]defaultFolder\)\n                [}])\n"),
         lambda m: m.group(1) + ",\n                saveToPhotos: item.canSaveToPhotos ? { [weak self] in self?.saveMedia(item, to: .photos) } : nil\n"),
        # A phone's picker is a bottom sheet; closing the picker closes the sheet too.
        (re.compile(r"(\n( +))(self[.]reactionPickerCoordinator[.]close\()"), lambda m: m.group(1) + "PadReactionSheet.dismiss()" + m.group(1) + m.group(3)),
        (re.compile(r"(\n        )(reactionPickerCoordinator[.]update\(\n            sourceView: reactionPickerSource,)"),
         lambda m: m.group(1) + "if PadReactionSheet.present(content, from: self) { return }" + m.group(1) + m.group(2)),
        # A phone opens a video in the viewer, as it does an image, instead of playing it in the timeline.
        (re.compile(r"if region[.]isVideo, !region[.]isSpoiler"), "if region.isVideo, UIDevice.current.userInterfaceIdiom != .phone, !region.isSpoiler"),
        # The long-press menu leads with the quick-reaction row the macOS hover bar shows.
        (re.compile(r"(\n( +)let canDelete = model[?][.]canDeleteMessage\(row[.]message\) == true\n +let menu = NSMenu\(\)\n +menu[.]autoenablesItems = false\n)"),
         lambda m: m.group(1) + m.group(2) + "if let quickReactions = quickReactionMenuItem(for: row.message, react: actions.react) {\n" + m.group(2) + "    menu.addItem(quickReactions)\n" + m.group(2) + "    menu.addItem(.separator())\n" + m.group(2) + "}\n"),
        (re.compile(r"guard let hit,\n(\s+)let reaction = hit.reaction,"), lambda m: f"guard isFrontmostAtPointer,\n{m.group(1)}let hit,\n{m.group(1)}let reaction = hit.reaction,"),
    ],
    # arrowEdge means the anchor's edge on macOS but the popover's edge on iOS, where
    # it is also strict: a popover forced toward a window edge collapses. Without it,
    # iPadOS picks a side that fits, as macOS does when the requested side has no room.
    "ServerTagCard.swift": [
        (re.compile(r"[.]popover\(isPresented: [$]isPresented, arrowEdge: [.]bottom\)"), ".popover(isPresented: $isPresented)"),
    ],
    "NativeMemberListViewBridge.swift": [
        (re.compile(r"(final class NativeMemberListScrollView: NSScrollView [{]\n)"), lambda m: m.group(1) + "    override var ak_insetsBelowToolbar: Bool { true }\n\n"),
        (re.compile(r"width: max\(0, contentSize[.]width\)"), "width: max(0, nsContentSize.width)"),
    ],
    # The pickers open over the button that triggered them, and a glass arrow says which.
    # A phone's reaction picker is a bottom sheet like the composer's, not a screen-sized popover pointing at a tiny button.
    "MessageInteractionOverlays.swift": [
        (re.compile(r"(            StableReactionPickerPresenter\(\n                isPresented: )([$]isPickerPresented)(,\n.*?\) [{]\n)(                EmojiPickerView\(.*?\n                \)\n)(            [}]\n            [.]frame\(\n                width: width,\n                height: height\n            \)\n        [}]\n)", re.S),
         lambda m: m.group(1) + "padPopoverBinding(" + m.group(2) + ")" + m.group(3) + m.group(4) + m.group(5)
         + "        .sheet(isPresented: padSheetBinding($isPickerPresented)) {\n" + m.group(4) + "                    .padding(.top, 16)\n                    .presentationDetents([.medium, .large])\n                    .presentationDragIndicator(.visible)\n        }\n"),
        # A phone has no Esc or Return key to hint at, so Cancel and Save show their titles alone.
        (re.compile(r"( +)(Text\(key\)\n.*?[.]accessibilityHidden\(true\)\n)", re.S),
         lambda m: m.group(1) + "if UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(1) + m.group(2) + m.group(1) + "}\n"),
    ],
    "StableReactionPickerPopover.swift": [
        (re.compile(r"(            popover[.]behavior = behavior\n)"), lambda m: m.group(1) + "            popover.showsArrow = true\n"),
    ],
    "StableAnchoredPopover.swift": [
        (re.compile(r"!self[.]isInsidePopover\(event[.]window, popover: popover\)"), "!popover.ak_contains(event)"),
        (re.compile(r"popover[.]contentViewController[?][.]view[.]window[?][.]ignoresMouseEvents =\s*configuration[.]ignoresMouseEvents"),
         "popover.contentViewController?.view.isUserInteractionEnabled = !configuration.ignoresMouseEvents"),
    ],
    "PopoverEscapeKeyCoordinator.swift": [
        (re.compile(r"arrowEdge: arrowEdge\n"), "arrowEdge: nil\n"),
        (re.compile(r"^( +)(content\((?:value)?\))\n( +)[.]background [{]", re.M),
         lambda m: f"{m.group(1)}{m.group(2)}\n{m.group(3)}.fixedSize()\n{m.group(3)}.presentationCompactAdaptation(.popover)\n{m.group(3)}.presentationSizing(.fitted)\n{m.group(3)}.background {{"),
    ],
    "NativeMemberListCanvasView.swift": [
        (re.compile(r"override func draw\(_ dirtyRect: NSRect\) [{]"), "func drawCanvas(_ dirtyRect: NSRect) {"),
        (re.compile(r"(    var avatarOverlays: \[ItemID: NSHostingView<AnyView>\] = \[:\]\n)"),
         lambda m: m.group(1) + "    var padRowAccessories: [ItemID: (member: Member, host: NSHostingView<AnyView>)] = [:]\n"),
        (re.compile(r"(    override func updateTrackingAreas\(\) [{])"), lambda m: """    private lazy var viewportBacking: NSViewportBackingView = {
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

""" + m.group(1)),
    ],
    # A phone keeps every visible row's controls up (PadMemberRowAccessories), so the hovered row adds none.
    "NativeMemberListOverlays.swift": [
        (re.compile(r"(            installAvatarOverlays\(in: visible\)\n)"), lambda m: m.group(1) + "            installPadRowAccessories(in: visible)\n"),
        (re.compile(r"        if let accessory = rowAccessory[?]\(member\) [{]"),
         "        if UIDevice.current.userInterfaceIdiom != .phone, let accessory = rowAccessory?(member) {"),
    ],
    "DiscordCaptchaPresentation.swift": [
        # A fixed 520-point panel is wider than a phone, and widens the sign-in screen behind it even while hidden.
        (re.compile(r"[.]frame\(width: InterfaceScale[.]metric\(520\), height: InterfaceScale[.]metric\(590\)\)"),
         # On a phone the panel holds just the checkbox until the picture challenge opens and needs a phone-sized 430 points.
         ".frame(maxWidth: InterfaceScale.metric(520)).frame(height: InterfaceScale.metric(challengeOpened ? 430 : 110))\n                .animation(.spring(duration: 0.35), value: challengeOpened)\n                .onReceive(NotificationCenter.default.publisher(for: .init(\"SakuraCordCaptchaOpened\")).receive(on: RunLoop.main)) { _ in challengeOpened = true }"),
        (re.compile(r"(    let interactionRequired: \(\) -> Void\n    let onToken: \(String[?]\) -> Void\n)"),
         lambda m: m.group(1) + "    @State private var challengeOpened = false\n"),
        (re.compile(r"( *)guard event == [.]open else [{] return [}]\n"),
         lambda m: m.group(0) + m.group(1) + "NotificationCenter.default.post(name: .init(\"SakuraCordCaptchaOpened\"), object: nil)\n"),
        (re.compile(r'webView[.]setValue\(false, forKey: "drawsBackground"\)'), "webView.isOpaque = false; webView.backgroundColor = .clear; webView.scrollView.backgroundColor = .clear"),
    ],
    # iPadOS draws its sidebar toggle where macOS draws the server name; keep the
    # toggle at the sidebar's trailing edge, which is where macOS places it.
    # macOS sets this through a private NSApplication accent.
    "AppAccentColorController.swift": [
        (re.compile(r"    func start\(\) [{].*?\n    [}]\n.*?    func apply\(\) [{].*?\n    [}]\n", re.S),
         """    func start() {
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
"""),
    ],
    "MyAccountSettingsPage.swift": [
        # A phone's account page ends its identity with sign-out and a full reset.
        (re.compile(r"(                if let details = accountState[.]details [{]\n                    AccountInformationSection)"),
         lambda m: "                PadAccountDangerSection(model: model)\n\n" + m.group(1)),
    ],
    "SettingsView.swift": [
        # A column's background belongs to its content here; set outside the split view it does nothing.
        (re.compile(r"[.]navigationSplitViewColumnWidth\(min: 190, ideal: 220, max: 280\)"),
         lambda m: ".containerBackground(.clear, for: .navigation)\n            " + m.group(0)),
        (re.compile(r"(profileEditor: profileEditor\n            \))(\n        [}]\n        [.]searchable)"),
         lambda m: m.group(1) + "\n            .containerBackground(.clear, for: .navigation)" + m.group(2)),
        # Searching hides the navigation bar by default, which pulled the results up under the sheet's top edge.
        (re.compile(r"([.]searchFocused\([$]isSearchFocused\)\n)"),
         lambda m: m.group(1) + "        .searchPresentationToolbarBehavior(.avoidHidingContent)\n"),
        # The compact stack is told outright to show the page a result chose, since it can lose the push to the search that is closing.
        (re.compile(r"onSearchResultActivated: dismissSearchFocus"),
         "onSearchResultActivated: { compactColumn = .detail; dismissSearchFocus() }"),
        # A page asked for from outside Settings, such as by an update notification, would otherwise stay behind the list of pages.
        (re.compile(r"(            guard let request = navigationRouter[.]request else [{] return [}]\n)"),
         lambda m: m.group(1) + "            compactColumn = .detail\n"),
        # A phone shows one column at a time, and starts on the list of pages rather than the first page.
        (re.compile(r"(    @State private var columnVisibility: NavigationSplitViewVisibility = [.]all\n)"),
         lambda m: m.group(1) + "    @State private var compactColumn: NavigationSplitViewColumn = .sidebar\n"),
        (re.compile(r"NavigationSplitView\(columnVisibility: [$]columnVisibility\) [{]"),
         "NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $compactColumn) {"),
        (re.compile(r"minWidth: InterfaceScale[.]windowLength\(1060, axis: [.]horizontal\)"), "minWidth: 0"),
        # macOS sizes its window to this; a sheet has its own width, and the rest was left empty.
        (re.compile(r"maxWidth: InterfaceScale[.]windowLength\(1060, axis: [.]horizontal\)"), "maxWidth: .infinity"),
        (re.compile(r"(\n        case [.]about:\n            AboutSettingsPage\()"),
         lambda m: "\n        case .liveActivities:\n            LiveActivitiesSettingsView(model: model, state: state)"
         "\n        case .appIntents:\n            AppIntentsSettingsView(model: model, state: state)"
         "\n        case .experimental:\n            ExperimentalSettingsView(state: state)" + m.group(1)),
    ],
    # Live Activities and App Intents are the phone's own, so their pages and links exist only here.
    "SettingsDeepLinkDestination.swift": [
        (re.compile(r'(\n        case [.]about: "about")'), lambda m: '\n        case .liveActivities: "live-activities"\n        case .appIntents: "app-intents"\n        case .experimental: "experimental"' + m.group(1)),
    ],
    # A compact window shows one column at a time; the overflow button can hold everything.
    "WorkspaceToolbarItems.swift": [
        # Touch targets, as Apple recommends for a finger.
        (re.compile(r"[.]frame\(minHeight: 36\)"), ".frame(minHeight: 44)"),
        (re.compile(r"[.]frame\(minWidth: 36\)"), ".frame(minWidth: 44)"),
        (re.compile(r"static let iconSize: CGFloat = 17"), "static let iconSize: CGFloat = 21"),
        # A phone shows threads as a sheet; the anchored panel squeezes under the toolbar there.
        (re.compile(r"isPresented: isEnabled && model[.]threadBrowser[.]isPresented,"),
         "isPresented: isEnabled && model.threadBrowser.isPresented && UIDevice.current.userInterfaceIdiom != .phone,"),
        (re.compile(r"(        [)] [{] ThreadBrowserPopoverView\(model: model\) [}]\n            [.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity\)\n)(    [}]\n[}])"),
         lambda m: m.group(1) + """            .sheet(isPresented: padSheetBinding(Binding(
                get: { isEnabled && model.threadBrowser.isPresented },
                set: { if !$0 { model.dismissThreadBrowser() } }
            ))) {
                ThreadBrowserPopoverView(model: model)
                    .padding(.top, 16)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
""" + m.group(2)),
        (re.compile(r"(    var presentsPanels = true\n)"),
         lambda m: m.group(1) + "    @State private var openSubmenuID: String?\n    var gathersEverything = false\n    var privateChannel: Channel?\n"),
        # A phone's menu grows out of its button, as a system menu does, rather than appearing beside it.
        # The header redraws constantly in a call, and the native menu closed itself as it opened, so a call keeps the popup.
        (re.compile(r"(        )Button [{]\n            presenter[.]show\(menu\)\n        [}] label: [{]\n            Label\(\"More\", systemImage: \"chevron[.]right[.]2\"\)\n        [}]\n"),
         lambda m: m.group(1) + """Group {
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
                ForEach(Array(menu.sections.enumerated()), id: \\.offset) { _, section in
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
"""),
        (re.compile(r"        return ThreadActionsMenu\(sections: \[entries\]"),
         "        if gathersEverything { entries += padGatheredEntries }\n        return ThreadActionsMenu(sections: [entries]"),
        (re.compile(r"(    private var menu: ThreadActionsMenu [{]\n)"),
         lambda m: """    private func padCall(_ channel: Channel, withVideo: Bool) {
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

""" + m.group(1)),
    ],
    "RootView.swift": [
        # One chain this long is more than the type checker will solve in its time limit, and it gives up on
        # whichever closure it reaches first; the presentation modifiers form the second property.
        (re.compile(r"@ViewBuilder private var workspace: some View [{]\n"),
         "@ViewBuilder private var workspaceContent: some View {\n"),
        (re.compile(r"(        [}]\n)(        [.]modifier\(ExpandedProfilePresentationModifier\(model: model\)\)\n)"),
         lambda m: m.group(1) + "    }\n\n    @ViewBuilder private var workspace: some View {\n        workspaceContent\n" + m.group(2)),
        # Typed closures keep this title-measuring chain inside the type checker's time limit on a loaded build machine.
        (re.compile(r"[.]onGeometryChange\(for: CGFloat[.]self\) [{] proxy in\n( +)proxy[.]size[.]width\n( +)[}] action: [{] width in\n"),
         lambda m: ".onGeometryChange(for: CGFloat.self) { (proxy: GeometryProxy) -> CGFloat in\n" + m.group(1) + "proxy.size.width\n" + m.group(2) + "} action: { (width: CGFloat) in\n"),
        # The toolbar sizes the title's pill from a separately measured copy; centring the name inside it keeps it
        # centred when that width is a little off, instead of leaving it hugging the leading edge.
        (re.compile(r"(            VStack\(alignment: )[.]leading(, spacing: 0\) \{\n                Text\(title\))"),
         lambda m: m.group(1) + ".center" + m.group(2)),
        # Only the main conversation title fills its pill; side-chat titles sharing the label stay leading-aligned.
        (re.compile(r"(            [.]padding\([.]horizontal, 8\)\n            [.]padding\([.]vertical, 5\)\n)"),
         lambda m: "            .frame(maxWidth: .infinity)\n" + m.group(1)),
        (re.compile(r"(            [.]padding\([.]vertical, 5\)\n)(        [}]\n        [.]allowsHitTesting\(presentation[.]topic != nil\))"),
         lambda m: m.group(1) + "            .contentShape(.rect)\n" + m.group(2)),
        # A phone's quick switcher drops in from the top like Spotlight, rather than appearing at once.
        (re.compile(r"presentation == [.]quickSwitcher [?] [.]instantKeyboardOwned : [.]standard"),
         "presentation == .quickSwitcher ? WindowModalBehavior(animates: true, capturesEscape: false, retainsHostWhenDismissed: true) : .standard"),
        # Credential restoring shows the sign-in backdrop first, so it is dark like the sign-in that may follow.
        (re.compile(r"(                SakuraCordSignInBackdrop\(\)\n                    [.]ignoresSafeArea\(\)\n)"),
         lambda m: m.group(1) + "                    .preferredColorScheme(.dark)\n"),
        # A phone's intro waits for Continue rather than handing over to sign-in by itself.
        (re.compile(r"(    private var showsInitialOnboarding: Bool [{]\n        )model[.]hasPendingLaunchWelcome\n"),
         lambda m: m.group(1) + "model.hasPendingLaunchWelcome\n"),
        # A thread or forum post's title lists the people in it.
        (re.compile(r"(    var avatarIsMobile = false\n)(\}\n\nstruct ConversationToolbarLabel)"),
         lambda m: m.group(1) + "    var thread: MessageThreadSummary?\n" + m.group(2)),
        (re.compile(r"return [.]init\(title: label[.]title, systemImage: SakuraCordSystemSymbol[.]thread\)"),
         "return .init(title: label.title, systemImage: SakuraCordSystemSymbol.thread, thread: conversation.isThread ? model.openThread : nil)"),
        # Tapping a group chat's title lists its members, as the topic does for a channel.
        (re.compile(r"            if presentation[.]topic != nil [{] isTopicPresented[.]toggle[(][)] [}]\n"),
         "            if presentation.topic != nil { isTopicPresented.toggle() } else if isGroup || presentation.thread != nil { topicPresentation.isMembers.toggle() } else if presentation.avatarChannel?.kind == .directMessage, let user = presentation.avatarChannel?.recipients.first { showProfile(user) }\n"),
        (re.compile(r"[.]allowsHitTesting[(]presentation[.]topic != nil[)]"), ".allowsHitTesting(presentation.topic != nil || presentation.avatarChannel != nil || presentation.thread != nil)"),
        (re.compile(r"(    @State private var isTopicPresented = false\n)"),
         lambda m: m.group(1) + "\n    private var isGroup: Bool { presentation.avatarChannel?.kind == .groupDirectMessage }\n"),
        (re.compile(r"(        [.]onChange\(of: presentation[.]title\) [{] isTopicPresented = false [}]\n)"),
         lambda m: m.group(1) + """        .popover(isPresented: $topicPresentation.isMembers, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(presentation.thread.map { model?.threadMembersByID[$0.id] ?? [] } ?? model?.directMessageInspectorSections.flatMap(\\.members) ?? []) { member in
                        MemberRow(member: member, isSelected: false) { showProfile(member.user) }
                    }
                }
                .padding(8)
            }
            .frame(width: 300)
            .frame(maxHeight: 380)
            .task { if let thread = presentation.thread { try? await model?.loadThreadMembers(thread) } }
            .presentationCompactAdaptation(.popover)
        }
"""),
        (re.compile(r"(    private var isGroup: Bool [{][^\n]*[}]\n)"),
         lambda m: m.group(1) + """
    private func showProfile(_ user: User) {
        let wasListing = topicPresentation.isMembers
        topicPresentation.isMembers = false
        Task {
            // The member list must finish closing before another presentation can start.
            if wasListing { try? await Task.sleep(for: .milliseconds(350)) }
            model?.padShowProfile(user)
        }
    }
"""),
        # Members, like the topic, live outside the toolbar item so rebuilding it does not close them. These run after the member rules, which anchor on the original text.
        # The topic popover's open flag lives outside the toolbar item, which is rebuilt as its content changes,
        # and the whole padded title is the tap target.
        (re.compile(r"    @State private var isTopicPresented = false\n"), "    @Bindable private var topicPresentation = PadTopicPresentation.shared\n"),
        (re.compile(r"if presentation[.]topic != nil [{] isTopicPresented[.]toggle\(\) [}]"), "if presentation.topic != nil { topicPresentation.isPresented.toggle() }"),
        (re.compile(r"isPresented: \$isTopicPresented,"), "isPresented: $topicPresentation.isPresented,"),
        (re.compile(r"[.]onChange\(of: presentation[.]title\) [{] isTopicPresented = false [}]"),
         ".onChange(of: presentation.title) { topicPresentation.isPresented = false }"),
        # A phone keeps the topic a small popover grown out of the title, rather than adapting it to a sheet.
        (re.compile(r"(        [.]interfaceScaleRoot\(\)\n)(    [}]\n[}]\n\n/// Friends categories)"),
         lambda m: m.group(1) + "        .presentationCompactAdaptation(.popover)\n" + m.group(2)),
        # The phone's toolbar pill is a touch target and the main place the conversation is named, so it reads larger.
        (re.compile(r"        self[.]textSize = textSize\n"), "        self.textSize = textSize + 3\n"),
        (re.compile(r"(                DirectMessageAvatar\(\n                    channel: avatarChannel,\n                    size: )24,"), lambda m: m.group(1) + "32,"),
        (re.compile(r"(    private func padCollapseSidebar\(\) [{]\n)"), lambda m: m.group(1) + "        PadLayout.forModel(model).drawerIsOpen = false\n"),
        # The upload progress panel floats over the workspace, so it is Liquid Glass rather than a shadowed material.
        (re.compile(r"[.]background\([.]regularMaterial, in: RoundedRectangle\(cornerRadius: InterfaceScale[.]metric\(16\)\)\)\n\s+[.]shadow\(radius: InterfaceScale[.]metric\(18\)\)"),
         ".glassEffect(.regular, in: .rect(cornerRadius: InterfaceScale.metric(16)))"),
        # Opaque columns would hide the theme's gradient, leaving only its tinted surfaces.
        (re.compile(r"[.]interfaceScaleRoot\(\)(\n *[.]opacity\(model[.]isSwitchingAccounts [?] 0 : 1\))"),
         lambda m: ".interfaceScaleRoot()\n            .containerBackground(.clear, for: .navigation)" + m.group(1)),
        (re.compile(r'[.]navigationTitle\(""\)'), lambda m: '.containerBackground(.clear, for: .navigation)\n            ' + m.group(0)),
        (re.compile(r"(    @State private var columnVisibility: NavigationSplitViewVisibility = [.]all\n)"),
         lambda m: m.group(1) + "    @State private var padWindowIsNarrow = false\n    @State private var padWindowWidth: CGFloat = 0\n"),
        (re.compile(r"selection: [$]model[.]channelSidebarSelection,"),
         lambda m: "selection: Binding(\n                        get: { model.channelSidebarSelection },\n                        set: { model.channelSidebarSelection = $0; padCollapseSidebar() }\n                    ),"),
        (re.compile(r"[.]interfaceScaleRoot\(\)(\n( *)[.]onGeometryChange\(for: CGFloat[.]self\) [{] proxy in\n *proxy[.]frame\(in: [.]global\)[.]minX)"),
         lambda m: ".interfaceScaleRoot()\n" + m.group(2) + ".frame(width: padWindowIsNarrow && columnVisibility != .detailOnly ? padWindowWidth : nil, alignment: .leading)\n" + m.group(2) + ".frame(maxWidth: .infinity, alignment: .leading)\n" + m.group(2) + ".onGeometryChange(for: CGFloat.self) { $0.size.width } action: { PadLayout.forModel(model).detailWidthChanged($0, model: model) }" + m.group(1)),
        (re.compile(r"[.]environment\(\\[.]composerDropInteraction, composerDropInteraction\)"),
         lambda m: ".modifier(PadConversationFollower(model: model))\n        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { padWindowWidthChanged($0) }\n        " + m.group(0)),
        (re.compile(r"\s*[.]frame\(\s*minWidth: InterfaceScale[.]windowLength\(860, axis: [.]horizontal\),\s*minHeight: InterfaceScale[.]windowLength\(600, axis: [.]vertical\)\s*\)"), ""),
        (re.compile(r"(                MemberInspectorToolbarButton\(model: model\)\n            [}]\n)(        [}]\n        [.]titlebarButtons\(\))"),
         lambda m: m.group(1) + "            ConversationOverflowToolbarMenu(\n                model: model,\n                pinsChannelID: pinsChannelID,\n                offersThreads: offersThreads,\n                presentsPanels: presentsPanels,\n                gathersEverything: true,\n                privateChannel: selectedPrivateChannel\n            )\n" + m.group(2)),
        (re.compile(r"(private func fullWidthTitlebarActions\([^\n]*-> some View [{]\n)(        HStack\(spacing: ChatChromeMetrics[.]toolbarItemEdgeInset\) [{].*?\n        [}])\n(        [.]titlebarButtons\(\))", re.S),
         # A toolbar item is offered more width than the bar has, so on a phone the full row "fits" and squeezes the title under it.
         lambda m: m.group(1) + "        ViewThatFits(in: .horizontal) {\n        if UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(2) + "\n        }\n            HStack(spacing: ChatChromeMetrics.toolbarItemEdgeInset) {\n                ConversationOverflowToolbarMenu(model: model, pinsChannelID: thread.id, offersThreads: false, presentsPanels: presentsPanels, gathersEverything: true)\n                ThreadActionsToolbarMenu(model: model, thread: thread, surface: .fullView)\n            }\n        }\n" + m.group(3)),
        (re.compile(r"[.]navigationSplitViewColumnWidth\(\s*min: ChatChromeMetrics[.]serverRailWidth"),
         lambda m: ".toolbar(removing: .sidebarToggle)\n            .toolbar { ToolbarItem(placement: .topBarTrailing) { if UIDevice.current.userInterfaceIdiom != .phone { padSidebarToggle } } }\n            .navigationTitle(sidebarDisplayName)\n            .ignoresSafeArea(.container, edges: .bottom)\n            .toolbarTitleDisplayMode(.inline)\n            " + m.group(0)),
        # The server name is the sidebar page's own title on a phone, not an overlay on the conversation.
        (re.compile(r"(                if columnVisibility != [.]detailOnly) [{]\n(                    if model[.]isSwitchingAccounts [{]\n                        SkeletonShimmerTimeline)"),
         lambda m: m.group(1) + ", UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(2)),
        # A phone has room for the search button and "»" only; the Back button already reopens the sidebar.
        (re.compile(r'(// A narrow conversation keeps Members and gathers the rest into "[»]"[.]\n        return ViewThatFits\(in: [.]horizontal\) [{]\n)(            HStack.*?\n            [}]\n            HStack.*?\n            [}]\n)(            ConversationOverflowToolbarMenu\()', re.S),
         lambda m: m.group(1) + "            if UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(2) + "            }\n" + m.group(3)),
        # A phone DM keeps its voice call in the toolbar, sharing one capsule with "»", which holds the video call,
        # so the name keeps the width.
        (re.compile(r"(            )(ConversationOverflowToolbarMenu\(\n +model: model,\n +pinsChannelID: pinsChannelID,\n +offersThreads: offersThreads,\n +presentsPanels: presentsPanels,\n +gathersEverything: true,\n +)privateChannel: selectedPrivateChannel(\n +\)\n)(        [}]\n        [.]titlebarButtons\(\))"),
         lambda m: f"{m.group(1)}if UIDevice.current.userInterfaceIdiom == .phone {{\n{m.group(1)}    HStack(spacing: 0) {{\n{m.group(1)}        conversationCallActions\n{m.group(1)}        {m.group(2)}privateChannel: selectedPrivateChannel{m.group(3)}{m.group(1)}    }}\n{m.group(1)}    .titlebarButtons(grouped: true)\n{m.group(1)}    .glassEffect(.regular.interactive(), in: Capsule())\n{m.group(1)}}} else {{\n{m.group(1)}    {m.group(2)}privateChannel: selectedPrivateChannel{m.group(3)}{m.group(1)}}}\n{m.group(4)}"),
        (re.compile(r"(\n        )(Button [{]\n            Task [{]\n                if model[.]joinablePrivateCall\(in: channel[.]id\) != nil [{]\n                    await model[.]joinPrivateCall\(in: channel, withVideo: true\).*?Join Ongoing Call with Video\"\n        [)]\n)", re.S),
         lambda m: m.group(1) + "if UIDevice.current.userInterfaceIdiom != .phone {\n" + "".join("    " + line if line.strip() else line for line in ("        " + m.group(2)).splitlines(keepends=True)) + "        }\n"),
        # Beside a DM's call buttons a phone's title has room for the name alone, not the handle under it.
        (re.compile(r"(                    [.]lineLimit\(1\)\n                )if let subtitle [{]"),
         lambda m: m.group(1) + "if let subtitle, UIDevice.current.userInterfaceIdiom != .phone {"),
        (re.compile(r"(                    size: UIDevice[.]current[.]userInterfaceIdiom == [.]phone [?] )32( : 24,)"), lambda m: m.group(1) + "28" + m.group(2)),
        (re.compile(r"(            [)]\n            [.]padding\([.]horizontal, )8(\)\n            [.]padding\([.]vertical, 5\)\n        [}]\n        [.]allowsHitTesting\(presentation[.]topic)"),
         lambda m: m.group(1) + "2" + m.group(2)),
        # The split view's own view is opaque unless told otherwise; told only through its columns, it now and then came up white over the theme.
        (re.compile(r"(\n( +)[.]containerBackground\([.]clear, for: [.]navigation\)\n +[.]navigationTitle\(\"\"\))"),
         lambda m: m.group(1) + f"\n{m.group(2)}.containerBackground(.clear, for: .navigationSplitView)"),
        (re.compile(r"[.]toolbar [{]\s*detailToolbar\s*[}]"),
         ".toolbar {\n                detailToolbar\n                ToolbarItem(placement: .topBarLeading) { if columnVisibility == .detailOnly, UIDevice.current.userInterfaceIdiom != .phone { padSidebarToggle } }\n                ToolbarItem(id: \"pad-search\") { PadToolbarSearchField(model: model) }\n                    .sharedBackgroundVisibility(PadToolbarSearch.shared.isVisible && PadToolbarSearch.shared.alpha >= 0.5 && !PadLayout.forModel(model).collapsesSearch ? .visible : .hidden)\n            }"),
        (re.compile(r"\n +[.]modifier\(MessageSearchToolbarModifier\(\s*model: model,\s*search: search,\s*prompt: prompt\s*\)\)"), ""),
        # Below the real toolbar row: on iPadOS that row is inside the split view, not above the root.
        (re.compile(r"[.]padding\([.]trailing, toolbarMetrics[.]trailingInset\)"),
         ".onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { PadToolbarSearch.shared.autocompleteFrame = $0 }\n                    .padding(.trailing, toolbarMetrics.trailingInset)\n                    .padding(.top, toolbarMetrics.bottomInset)\n                    .ignoresSafeArea()"),
        # A background on a toolbar button is not dependably installed on iPadOS, so the
        # panels anchor from outside the toolbar, under their buttons.
        (re.compile(r"\s*[.]background [{]\s*StableAnchoredPopoverPresenter\(\s*isPresented: model[.](?:inbox|pinnedMessages)[.]isPresented,.*?[.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity\)\s*[}]", re.S), ""),
        (re.compile(r"([.]overlay\(alignment: [.]topLeading\) [{]\s*ZStack\(alignment: [.]topLeading\) [{]\s*SakuraCordTextInputAccentBridge)"),
         lambda m: ".overlay(alignment: .topTrailing) { padToolbarPanels }\n        " + m.group(1)),
        (re.compile(r"(    @ViewBuilder private var workspace: some View [{])"),
         lambda m: """    private func padCollapseSidebar() {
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
                isPresented: !usesWorkspaceTitlebar && model.inbox.isPresented,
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

""" + m.group(1)),
        # The drawer navigation style lays the workspace over a second copy of the sidebar,
        # so the sidebar is shared, and a drawer workspace starts on its conversation.
        (re.compile(r"(    @ViewBuilder private var workspaceContent: some View [{]\n        @Bindable var model = model\n        NavigationSplitView\(columnVisibility: [$]columnVisibility)\) [{]\n(            HStack\(spacing: 0\) [{]\n                ServerRailContainer.*?            [.]toolbarTitleDisplayMode\([.]inline\)\n)", re.S),
         lambda m: "    private var padSidebar: some View {\n" + m.group(2) + "    }\n\n" + m.group(1) + ", preferredCompactColumn: $padCompactColumn) {\n            padSidebar\n"),
        (re.compile(r"(    @State private var columnVisibility: NavigationSplitViewVisibility = [.]all\n)(    @State private var padWindowIsNarrow)"),
         lambda m: m.group(1) + "    @State private var padCompactColumn: NavigationSplitViewColumn = .sidebar\n" + m.group(2)),
        (re.compile(r"(            [.]containerBackground\([.]clear, for: [.]navigation\)\n            [.]navigationTitle\(\"\"\)\n)"),
         lambda m: m.group(1) + "            .modifier(PadDrawerDetailChrome(model: model))\n"),
        (re.compile(r"(        [.]modifier\(PadConversationFollower\(model: model\)\))"),
         lambda m: "        .modifier(PadDrawerHost(model: model, compactColumn: $padCompactColumn) { padSidebar })\n" + m.group(1)),
        # The workspace titlebar sits in the window, so it fades out as the drawer slides the conversation away.
        # It stays mounted, since rebuilding it on every close made the title pills appear late.
        (re.compile(r"(            [.]background [{]\n                if usesWorkspaceTitlebar)( [{]\n                    WorkspaceTitlebar\()"),
         lambda m: m.group(1) + ", UIDevice.current.userInterfaceIdiom != .phone || padCompactColumn == .detail || PadNavigationStyle.opensServersOnList" + m.group(2)),
        (re.compile(r"(showsSearch: model[.]showsWorkspaceMessageSearch \|\| model[.]showsLocalToolbarSearch)(\n\s+\)\n\s+[.]frame\(width: 0, height: 0\))"),
         lambda m: m.group(1) + ",\n                        drawerOffset: PadLayout.forModel(model).drawerOffset,\n                        drawerProgress: PadLayout.forModel(model).drawerProgress,\n                        coveredByMediaViewer: model.mediaViewerPresentation != nil,\n                        leadingBarItems: PadDrawerDetailChrome.leadingBarItems(model)" + m.group(2)),
        # The pad search item joins the toolbar on Browse Channels; at low priority the switch was dropped then, with no way back.
        (re.compile(r"(                    if width > 0 [{] customizationModePickerWidth = width [}]\n                [}]\n            [}]\n)            [.]visibilityPriority\([.]low\)\n"),
         lambda m: m.group(1)),
        # A phone's principal toolbar slot is narrower than "Customize | Browse Channels", which clipped the switch.
        (re.compile(r'(                    Text\("Customize"\)[.]tag\(false\)\n                    )Text\("Browse Channels"\)'),
         lambda m: m.group(1) + 'Text(UIDevice.current.userInterfaceIdiom == .phone ? "Browse" : "Browse Channels")'),
        (re.compile(r"(            [.]navigationTitle\(sidebarDisplayName\)\n)"),
         lambda m: m.group(1) + """            .padSidebarTitle(sidebarDisplayName) {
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
                // Messages searches its conversations in place; a server keeps the Quick Switcher.
                if selectedGuild == nil {
                    PadDirectMessageSearch(model: model)
                } else {
                    Button { model.presentQuickSwitcher() } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("Quick Search")
                }
            }
"""),
    ],
    # The search field is a UITextField, which macOS's check would miss, sending typing to the composer.
    # Quick Look's macOS view does not exist on iPadOS; its controller is the equivalent.
    "MediaViewerFile.swift": [
        # Fixed widths from the Mac overflow a phone-width screen.
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(400\)\)"), "frame(width: min(InterfaceScale.metric(400), UIScreen.appBounds.width - 24))"),
        (re.compile(r"^import QuickLookUI$", re.M), "import QuickLook"),
        (re.compile(r"private struct MediaViewerQuickLook: NSViewRepresentable [{].*?\n[}]\n", re.S),
         """private struct MediaViewerQuickLook: UIViewControllerRepresentable {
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
"""),
    ],
    # Siri can act on the message a banner is about, such as "mark that as unread".
    "NativeNotificationService.swift": [
        (re.compile(r"^import AppKit\n", re.M), "import AppIntents\nimport AppKit\n"),
        (re.compile(r"(            guildID: message[.]guildID [?][?] channel[?][.]guildID,\n.*?[)][.]userInfo\n)", re.S),
         lambda m: m.group(1) + "        content.appEntityIdentifiers = [\n            EntityIdentifier(for: MessageEntity.self, identifier: MessageEntity.id(channelID: message.channelID, messageID: message.id)),\n        ]\n"),
    ],
    # Staying connected in the background is what delivers notifications on iOS, and what they cost in battery.
    "NotificationsSettingsPage.swift": [
        (re.compile(r"^( +)NotificationSoundSettingsSection[(]$", re.M), lambda m: f"{m.group(1)}PadBackgroundConnectionSection()\n{m.group(0)}"),
    ],
    "NativeTimelineModels.swift": [
        (re.compile(r"fullRate\(on screen: NSScreen[?]\)"), "fullRate(on screen: UIScreen?)"),
    ],
    # Window coordinates run downward here, and the toolbar is inside the split view.
    "ToolbarObscuredScrollerInset.swift": [
        (re.compile(r"frameInWindow[.]maxY - window[.]contentLayoutRect[.]maxY"), "UIWindow.ak_toolbarBottomY - frameInWindow.minY"),
        (re.compile(r"styleMask[.]contains\([.]fullSizeContentView\) && locationInWindow[.]y > contentLayoutRect[.]maxY"), "locationInWindow.y < UIWindow.ak_toolbarBottomY"),
    ],
    "NativeForumBoardView.swift": [
        (re.compile(r"\binteractions\b"), "boardInteractions"),
        (re.compile(r"frameInWindow[.]maxY - window[.]contentLayoutRect[.]maxY"), "UIWindow.ak_toolbarBottomY - frameInWindow.minY"),
    ],
    # A UIScrollView is its own clip view, and vertical-only content has no sideways drift to pin.
    "NativeMessageTimelineView.swift": [
        # The rows ride up and down with the composer as the keyboard moves, wherever the reader is.
        (re.compile(r"( *)context[.]coordinator[.]update\(parent: self, scrollView: scrollView\)\n"),
         lambda m: m.group(1) + "scrollView.holdsBottomEdge = conversation.composerDestination != nil\n" + m.group(0)),
        (re.compile(r"/// Keeps the timeline's horizontal scroll position at zero[.].*?final class NativeTimelineClipView: NSClipView [{].*?\n[}]\n", re.S), ""),
        (re.compile(r"\n *// The timeline only scrolls vertically, wherever it is placed[.]\n *scrollView[.]contentView = NativeTimelineClipView\(\)"), ""),
    ],
    "FileTypeIconCache.swift": [
        (re.compile(r"NSWorkspace[.]shared[.]icon\(for: type\)[.]draw\(in: (CGRect\(x: 0, y: 0, width: pixels, height: pixels\))\)"),
         lambda m: f"if let icon = AKFileTypeIcon.cgImage(for: type) {{ context.draw(icon, in: {m.group(1)}) }}"),
    ],
    "ForumBoardAccessibility.swift": [
        (re.compile(r"subviews = subviews[.]filter [{] !\([$]0 is ForumBoardAccessibilityProxyView\) [}] [+] ordered"), "for proxy in ordered { addSubview(proxy) }"),
    ],
    "ForumChannelView.swift": [
        # A custom emoji drawn by a layer-backed view inside a chip's glass leaves its slot blank; SwiftUI drawing shows it.
        (re.compile(r"(maximumPixelDimension: max\(1, Int\(\(\(size [+] 4\) [*] 2\)[.]rounded\(\.up\)\)\),\n)(\s+\)\n\s+[.]frame\(width: size, height: size\))"),
         lambda m: m.group(1) + "                usesSwiftUIRendering: true\n" + m.group(2)),
        # The post composer is a bare hosting view, so SwiftUI's fileImporter has nothing to present from; the open panel presents from the window.
        (re.compile(r"addAttachments: [{] showsFileImporter = true [}]"),
         "addAttachments: {\n                        let panel = NSOpenPanel()\n                        panel.allowsMultipleSelection = true\n                        panel.begin { if $0 == .OK { addAttachments(panel.urls) } }\n                    }"),
        # A phone is too narrow for search, tags, sort and New Post in one row, which squeezed the tags to a sliver.
        (re.compile(r"(    var body: some View [{]\n)(        HStack[(]spacing: InterfaceScale[.]metric[(]10[)][)] [{]\n            // A side chat[\s\S]*?        [.]frame[(]height: InterfaceScale[.]metric[(]50[)][)]\n)(    [}]\n[}]\n\n/// The forum's tags on one line)"),
         lambda m: m.group(1) + "        if UIDevice.current.userInterfaceIdiom == .phone {\n"
             "            VStack(spacing: 0) {\n"
             "                HStack(spacing: InterfaceScale.metric(10)) {\n"
             "                    ForumSearchField(text: $searchText)\n"
             "                        .onChange(of: searchText) { _, value in model.updateForumSearch(value) }\n"
             "                    ForumNewPostButton(isEnabled: model.canCreateForumPosts) { presentsComposer = true }\n"
             "                }\n"
             "                .frame(height: InterfaceScale.metric(46))\n"
             "                HStack(spacing: InterfaceScale.metric(10)) {\n"
             "                    ForumTagStrip(model: model, channel: channel).id(channel.id)\n"
             "                    ForumSortMenu(model: model)\n"
             "                }\n"
             "                .frame(height: InterfaceScale.metric(46))\n"
             "            }\n"
             "            .padding(.horizontal, InterfaceScale.metric(14))\n"
             "        } else {\n" + m.group(2) + "        }\n" + m.group(3)),
        # Fixed widths from the Mac overflow a phone-width screen.
        (re.compile(r"frame\(minWidth: InterfaceScale[.]metric\(480\), minHeight: InterfaceScale[.]metric\(300\)\)"), "frame(minWidth: min(InterfaceScale.metric(480), UIScreen.appBounds.width - 24), minHeight: InterfaceScale.metric(300))"),
        # At a phone's width the full search field leaves the tag strip a sliver.
        (re.compile(r"[.]frame\(minWidth: InterfaceScale[.]metric\(100\), maxWidth: InterfaceScale[.]metric\(220\)\)"),
         ".frame(minWidth: InterfaceScale.metric(100), maxWidth: InterfaceScale.metric(150))"),
        (re.compile(r"geometry[.]containerSize"), "geometry.container__KEEPSize"),
        # Tags scroll beneath the Sort and New Post glass, so their edge fade sits under those buttons instead of in the gap before them.
        (re.compile(r"(    @Binding var searchText: String\n    @Binding var presentsComposer: Bool\n)"), lambda m: m.group(1) + "    @State private var controlsWidth: CGFloat = 0\n"),
        (re.compile(r"( *)ForumTagStrip\(model: model, channel: channel\)\n *[.]id\(channel[.]id\)\n *ForumSortMenu\(model: model\)\n *(ForumNewPostButton\(isEnabled: model[.]canCreateForumPosts\) [{] presentsComposer = true [}])\n"),
         lambda m: f"""{m.group(1)}ZStack(alignment: .trailing) {{
{m.group(1)}    ForumTagStrip(model: model, channel: channel)
{m.group(1)}        .id(channel.id)
{m.group(1)}        .safeAreaPadding(.trailing, controlsWidth)
{m.group(1)}    HStack(spacing: InterfaceScale.metric(10)) {{
{m.group(1)}        ForumSortMenu(model: model)
{m.group(1)}        {m.group(2)}
{m.group(1)}    }}
{m.group(1)}    .onGeometryChange(for: CGFloat.self) {{ $0.size.width + InterfaceScale.metric(10) }} action: {{ controlsWidth = $0 }}
{m.group(1)}}}
"""),
    ],
    # A post's pane is already the full view on a phone.
    "ThreadActionsMenu.swift": [
        (re.compile(r"if surface == [.]sidePane [{]\n( *sections[.]append\(\[ThreadMenuEntry\(\n *id: \"full-view\")"), lambda m: "if surface == .sidePane, UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(1)),
        # The phone's menu card is headed by the thread's name, so it is clear which thread the actions are for.
        (re.compile(r"(    let sections: \[\[ThreadMenuEntry\]\]\n)"), lambda m: m.group(1) + "    var title = \"\"\n"),
        (re.compile(r"(        if !destructive[.]isEmpty [{] sections[.]append\(destructive\) [}]\n        self[.]sections = sections\n)"), lambda m: m.group(1) + "        title = thread.name\n"),
        (re.compile(r"        let menu = NSMenu\(\)\n        menu[.]autoenablesItems = false\n        for \(index, section\)"), lambda m: m.group(0).replace("NSMenu()", "NSMenu(title: actionsMenu.title)")),
    ],
    "NativeTimelineCodeCopyControl.swift": [
        (re.compile(r"guard let layer else [{] return [}]"), "guard let layer: CALayer = layer else { return }"),
    ],
    "NativeTimelineCanvasDictionaryLookup.swift": [
        (re.compile(r"override func pressureChange"), "func pressureChange"),
    ],
    # A bitmap context's origin is at the bottom, and UIKit draws text for one at the top.
    "MediaViewer.swift": [
        (re.compile(r"(            saveToDefaultFolder: [{] save\(item, to: [.]defaultFolder\) [}])\n"),
         lambda m: m.group(1) + ",\n            saveToPhotos: item.canSaveToPhotos ? { save(item, to: .photos) } : nil\n"),
        # The Mac leaves room for the window's buttons and the previous/next arrows; a phone has neither.
        (re.compile(r"horizontalInset: 66,"), "horizontalInset: 0,"),
        (re.compile(r"(MediaViewerHeader\((?:.|\n)*?\n +[.]frame\(maxWidth: [.]infinity, maxHeight: [.]infinity, alignment: [.]topLeading\)\n +)[.]padding\([.]leading, InterfaceScale[.]metric\(72\)\)"),
         lambda m: m.group(1) + ".padding(.leading, 16)\n                    .padding(.trailing, 170)"),
        # The overlay ignores the safe area, so its top chrome would sit under the status bar and Dynamic Island.
        (re.compile(r"(\.padding\(\n\s+\.top,\n\s+MediaViewerTopChromeMetrics\.outerPadding)"), lambda m: m.group(1) + " + PadSafeArea.top"),
        (re.compile(r"topInset: MediaViewerTopChromeMetrics\.mediaTopInset"), "topInset: MediaViewerTopChromeMetrics.mediaTopInset + PadSafeArea.top"),
        # At the bottom, a tall video's scrubber sat in the home indicator's swipe zone, so dragging it switched apps; so did the thumbnails.
        (re.compile(r"bottomInset: presentation[.]items[.]count > 1 [?] 82 : 14,"), "bottomInset: (presentation.items.count > 1 ? 82 : 30) + PadSafeArea.bottom,"),
        (re.compile(r"[.]padding\([.]bottom, InterfaceScale[.]metric\(14\)\)"), ".padding(.bottom, InterfaceScale.metric(14) + PadSafeArea.bottom)"),
        (re.compile(r"presentation[.]items[.]count > 1 [?] 86 : 22"), "presentation.items.count > 1 ? 86 + PadSafeArea.bottom : 22"),
        (re.compile(r"[.]onExitCommand\(perform: close\)"), lambda m: ".modifier(PadMediaArrowKeys(move: move))\n        " + m.group(0)),
        # A tap on the image hides the controls and thumbnails (PadMediaArrowKeys).
        (re.compile(r"(private struct MediaViewerChromePresentationEffect: ViewModifier [{]\n)((?:.|\n)*?        let presentationProgress = isVisible)"),
         lambda m: m.group(1) + "    @Environment(\\.padMediaChromeHidden) private var padChromeHidden\n" + m.group(2) + " && !padChromeHidden"),
    ],
    "ConnectionBrand.swift": [
        (re.compile(r"let resourceURL = Bundle[.]module[.]url\("),
         lambda m: 'let resourceURL = Bundle.module.url(forResource: "pad-\\(resourceName)", withExtension: "png", subdirectory: "ConnectionIconsPNG") ?? Bundle.module.url(forResource: "pad-\\(resourceName)", withExtension: "png") ?? Bundle.module.url('),
    ],
    # A foreground window is often not the one being read on iPadOS, and banners show over it.
    "AppModelNotifications.swift": [
        (re.compile(r"appIsActive: applicationIsActive\n"), "appIsActive: false\n"),
        # The channel list leaves out channels the user can't see; their messages shouldn't notify either.
        (re.compile(r"(        guard message[.]type != [.]call else [{] return [}]\n)"),
         lambda m: m.group(1) + "        guard !hiddenChannelIDs.contains(message.channelID) else { return }\n"),
    ],
    "YouTubePlayerView.swift": [
        # Without this iOS takes the video fullscreen the moment it plays.
        (re.compile(r"(        configuration[.]mediaTypesRequiringUserActionForPlayback = \[\]\n)"), lambda m: m.group(1) + "        configuration.allowsInlineMediaPlayback = true\n"),
        # iOS pauses a video when it leaves fullscreen; resume what was playing.
        (re.compile(r"(        function onYouTubeIframeAPIReady\(\) [{]\n)"),
         lambda m: """        let wasPlaying = false;
        document.addEventListener('webkitfullscreenchange', () => {
            if (document.webkitFullscreenElement) { wasPlaying = player && player.getPlayerState() === 1; return; }
            if (wasPlaying) setTimeout(() => player.playVideo(), 300);
        });
""" + m.group(1)),
    ],
    "ComposerAttachmentTray.swift": [
        # A finger can't hover, so the tile's actions stay showing.
        (re.compile(r"@State private var isHovered = false"), "@State private var isHovered = true"),
        (re.compile(r"isHovered = hovering [}]"), "isHovered = true }"),
    ],
    "ForumAttachmentViews.swift": [
        # A finger can't hover, so the tile's actions stay showing.
        (re.compile(r"@State private var isHovered = false"), "@State private var isHovered = true"),
        (re.compile(r"isHovered = hovering [}]"), "isHovered = true }"),
        # Interactive glass lights a circle under the finger, which read as a stray round button inside the square tile.
        (re.compile(r"[.]regular[.]interactive\(\),\n(\s+in: ConcentricRectangle\(cornerRadius: InterfaceScale[.]metric\(14\))"), lambda m: ".regular,\n" + m.group(1)),
    ],
    "ProfileStylesControls.swift": [
        # The decoration is previewed on the person's own picture, not a blank disc.
        (re.compile(r'DecoratedAvatarView\(name: "", avatarURL: nil, decorationURL: profile[.]user[.]avatarDecorationURL'),
         "DecoratedAvatarView(name: profile.displayName, avatarURL: profile.avatarURL, decorationURL: profile.user.avatarDecorationURL"),
    ],
    "ProfileEditorSaveBar.swift": [
        (re.compile(r"view[.]saveButton[.]bezelColor = SakuraCordAccentColor[.]nsColor"),
         "view.saveButton.bezelColor = NSColor(PadAccent.vivid)"),
        # The full sentence is cut to a few letters beside two buttons on a phone, in text too small to read.
        (re.compile(r"(\"Careful — you have unsaved changes!\")"),
         lambda m: "UIDevice.current.userInterfaceIdiom == .phone ? \"Unsaved changes\" : " + m.group(1)),
        (re.compile(r"message[.]font = [.]interfaceSystemFont\(ofSize: NSFont[.]smallSystemFontSize\)"),
         "message.font = .interfaceSystemFont(ofSize: 15)"),
    ],
    # Diagnostics and issue reports name the device and system the app actually runs on.
    "DiagnosticsSettingsPage.swift": [
        (re.compile(r'Text\("macOS \\\(summary[.]system[.]macOSVersion\)"\)'),
         lambda m: 'Text("\\(UIDevice.current.systemName) \\(summary.system.macOSVersion)")'),
        (re.compile(r'Text\("Mac"\)'), "Text(UIDevice.current.model)"),
    ],
    "IssueReportDiagnostics.swift": [
        (re.compile(r'"macOS " [+] processInfo'), 'UIDevice.current.systemName + " " + processInfo'),
    ],
    # On iOS hw.model is the board ("D64AP"); hw.machine is the model ("iPhone14,3").
    "CurrentMacHardware.swift": [
        (re.compile(r'"hw[.]model"'), '"hw.machine"'),
    ],
    "MediaViewerContent.swift": [
        # The window's stage pan handles the swipe down, from beside a small picture too.
        (re.compile(r"\n *[.]simultaneousGesture\(swipeDownDismissal\)"), ""),
        (re.compile(r"([.]id\(playback\)\n +[.]frame\(width: fittedSize[.]width, height: fittedSize[.]height\)\n)( +)"),
         lambda m: m.group(1) + m.group(2) + ".clipShape(ConcentricRectangle.curve(18))\n" + m.group(2)),
        (re.compile(r"@GestureState private var liveMagnification"), "@State private var liveMagnification"),
        (re.compile(r"@GestureState private var liveTranslation"), "/// Where the pinch began, from the image's centre, so the image grows around the fingers rather than its centre.\n    @State private var pinchFocus: CGSize?\n    @State private var liveTranslation"),
        # Typed locals keep the offset's arithmetic within the type checker's time limit.
        (re.compile(r"( *)let proposedOffset = CGSize\(\n"),
         lambda m: m.group(1) + "let focus: CGSize = pinchFocus ?? .zero\n" + m.group(1) + "let focusShift: CGFloat = 1 - effectiveScale / scale\n" + m.group(0)),
        (re.compile(r"(width: offset[.]width \+ liveTranslation[.]width)(,\s*height: offset[.]height \+ liveTranslation[.]height)"),
         lambda m: m.group(1) + " + focus.width * focusShift" + m.group(2) + " + focus.height * focusShift"),
        (re.compile(r"\n *[.]gesture\(\s*MagnifyGesture\(\).*?(\n *[.]accessibilityLabel\(\"Media image\"\))", re.S), lambda m: m.group(1)),
        (re.compile(r"( *)MediaViewerTrackpadPanBridge\(\n"),
         lambda m: """                PadMediaZoomGestures(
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

""" + m.group(0)),
    ],
    "NativeEmojiPickerRow.swift": [
        (re.compile(r"(NSGraphicsContext[.]current[?][.]cgContext[.]clear\(CGRect\(x: 0, y: 0, width: cell, height: cell\)\)\n)( *)text[.]draw\(at: CGPoint\(x: \(cell - size[.]width\) / 2, y: \(cell - size[.]height\) / 2 [+] 1\)\)"),
         lambda m: m.group(1) + m.group(2) + "NSGraphicsContext.current?.cgContext.translateBy(x: 0, y: cell)\n" + m.group(2) + "NSGraphicsContext.current?.cgContext.scaleBy(x: 1, y: -1)\n" + m.group(2) + "text.draw(at: CGPoint(x: (cell - size.width) / 2, y: (cell - size.height) / 2 - 1))"),
    ],
    # The card's dynamic text colours vanish on the phone's blue outgoing bubble, so its text goes white.
    "MentionAttachmentRenderer.swift": [
        (re.compile(r"presentation[.]label as NSString"), "presentation.displayLabel as NSString"),
        # UIKit text ignores the shim's bottom-left flip and draws mirrored; every element is centred, so top-left is identical.
        (re.compile(r"NSImage[(]size: size, flipped: false[)]"), "NSImage(size: size, flipped: true)"),
    ],
    "NativeTimelineTextLayout.swift": [
        (re.compile(r"[(]presentation[.]label as NSString[)][.]size"), "(presentation.displayLabel as NSString).size"),
        (re.compile(r"(        private func resolvedTextBox\()"), lambda m: """        private func lit(_ box: NativeTimelineAttributedTextBox) -> NativeTimelineAttributedTextBox {
            guard integratesWithBubble, NativeTimelineBubbleLayout.context(for: message, source: source).isOutgoing else { return box }
            let text = NSMutableAttributedString(attributedString: box.value)
            text.addAttribute(.foregroundColor, value: NSColor.white, range: NSRange(location: 0, length: text.length))
            return NativeTimelineAttributedTextBox(text, layoutHeightAdjustment: box.layoutHeightAdjustment)
        }

""" + m.group(1)),
        (re.compile(r"NativeTimelineEmbedLayout[.](resolvedTextBox|plainTextBox)\(((?:(?!\n        [}]).)*?\n            )\)", re.S), lambda m: "lit(NativeTimelineEmbedLayout." + m.group(1) + "(" + m.group(2) + "))"),
    ],
    # A role colour is tinted onto its own chip, so light-mode text needs darkening to read.
    # The forwarded header's greys vanish on the phone's blue outgoing bubble.
    "NativeTimelineRowPainterMessage.swift": [
        (re.compile(r"usesGlass: settings[.]replyStyle == [.]glass,\n( +)glassShadow: settings[.]replyShadow,"),
         lambda m: "usesGlass: settings.replyStyle == .glass || settings.replyStyle == .glassShadow,\n" + m.group(1) + "glassShadow: settings.replyStyle == .glassShadow,"),
        (re.compile(r"usesGlass: \(input[.]model[?][.]interfaceSettings \?\? [.]defaults\)[.]replyStyle == [.]glass,\n( +)glassShadow: \(input[.]model[?][.]interfaceSettings \?\? [.]defaults\)[.]replyShadow"),
         lambda m: "usesGlass: [.glass, .glassShadow].contains((input.model?.interfaceSettings ?? .defaults).replyStyle),\n" + m.group(1) + "glassShadow: (input.model?.interfaceSettings ?? .defaults).replyStyle == .glassShadow"),
        # The reply line over a wallpaper was grey on grey: its preview takes nearly the full label colour and its
        # author's role colour is lifted toward white.
        (re.compile(r"foregroundColor\?[.]withAlphaComponent\(0[.]72\) \?\? [.]secondaryLabelColor"),
         "foregroundColor?.withAlphaComponent(0.72) ?? NSColor.labelColor.withAlphaComponent(0.92)"),
        (re.compile(r"[?] roleColor \?\? [.]labelColor : [.]labelColor\)"),
         "? (roleColor?.blended(withFraction: 0.4, of: .white) ?? .labelColor) : .labelColor)"),
        # Timestamps and day separators sit straight on the wallpaper, where secondary grey all but vanishes;
        # the label colour follows light and dark appearance, and the wallpaper's own tint keeps it legible.
        (re.compile(r"(input[.]layout[.]timestampText[?][.]draw[(]in: frame, color: )[.]secondaryLabelColor"),
         lambda m: m.group(1) + "NSColor.labelColor.withAlphaComponent(0.78)"),
        (re.compile(r"(color: )[.]tertiaryLabelColor(,\n +alignment: [.]center,\n +lineBreakMode: [.]byClipping\n +[)]\n +[}]\n +if let pinnedAt)"),
         lambda m: m.group(1) + "NSColor.labelColor.withAlphaComponent(0.7)" + m.group(2)),
        (re.compile(r"color: isUnread [?] MentionRed[.]nsColor : [.]secondaryLabelColor"),
         "color: isUnread ? MentionRed.nsColor : NSColor.labelColor.withAlphaComponent(0.78)"),
        # The glass reply bubble is real Liquid Glass: the canvas only reports where it sits (see PadReplyGlass).
        (re.compile(r"    private static func glassBubble[(]_ frame: CGRect, shadow: Bool[)] [{]\n.*?\n    [}]\n\n(    private static func referenceConnector)", re.S),
         lambda m: GLASS_BUBBLE + m.group(1)),
        (re.compile(r"NSColor[.]tertiaryLabelColor[.]withAlphaComponent\(0[.]72\)[.]setFill\(\)"),
         "(input.layout.bubbleRegion?.isOutgoing == true ? NSColor.white.withAlphaComponent(0.7) : NSColor.tertiaryLabelColor.withAlphaComponent(0.72)).setFill()"),
        (re.compile(r'(                "↗ Forwarded",\n                in: headerFrame,\n                font: italicFont,\n                color: )[.]secondaryLabelColor'),
         lambda m: m.group(1) + "input.layout.bubbleRegion?.isOutgoing == true ? .white : .secondaryLabelColor"),
        (re.compile(r"color: input[.]isForwardedSourceHovered [?] [.]labelColor : [.]secondaryLabelColor"),
         "color: input.layout.bubbleRegion?.isOutgoing == true ? .white : input.isForwardedSourceHovered ? .labelColor : .secondaryLabelColor"),
    ],
    "NativeTimelineRowPainterText.swift": [
        (re.compile(r"roleColor\(presentation[.]colorHex\) [?][?] [.]sakuraCordAccentColor"),
         "roleColor(presentation.colorHex).map { UITraitCollection.current.userInterfaceStyle == .dark ? $0 : ($0.blended(withFraction: 0.45, of: .black) ?? $0) } ?? .sakuraCordAccentColor"),
    ],
    "NativeTimelineCanvasPointerInput.swift": [
        # A finger on a reaction toggles it on lift, not as it lands, so a hold can show who reacted instead (PadReactionPress).
        (re.compile(r"(        pointer[.]reactionMouseMonitor = NSEvent[.]addLocalMonitorForEvents[(]\n            matching: )[.]leftMouseDown\n"),
         lambda m: m.group(1) + "UIDevice.current.userInterfaceIdiom == .phone ? [.leftMouseDown, .leftMouseDragged, .leftMouseUp] : .leftMouseDown\n"),
        (re.compile(r"(            else [{] return event [}]\n)(            let point = self[.]convert[(]event[.]locationInWindow, from: nil[)]\n            // An inline editor's suggestions)"),
         lambda m: m.group(1) + "            if event.type != .leftMouseDown { return self.padReactionPress.follow(event, in: self) ? nil : event }\n" + m.group(2)),
        (re.compile(r"            self[.]activateReactionPointerHit[(]hit[)]\n            return nil\n"),
         "            if !self.padReactionPress.begin(hit, in: self) { self.activateReactionPointerHit(hit) }\n            return nil\n"),
        (re.compile(r"[}] else if attachment[.]mediaKind == [.]video [{]"), "} else if attachment.mediaKind == .video, UIDevice.current.userInterfaceIdiom != .phone {"),
        # An anchored popover is clipped by a phone's screen edges; the shared profile card replaces it.
        (re.compile(r"( *)(let requestID = model[.]showProfile[(]for: user, sourceMessage: sourceMessage[)]\n)"),
         lambda m: m.group(1) + "model.padShowProfile(user, sourceMessage: sourceMessage); return\n" + m.group(0)),
        # A touch would leave a row's action capsule hovered over its text; a phone reaches those actions by long press.
        (re.compile(r"!suppressesHoverPresentation && !WorkspaceLayoutMotion[.]isMoving"),
         "!suppressesHoverPresentation && !WorkspaceLayoutMotion.isMoving && UIDevice.current.userInterfaceIdiom != .phone"),
        (re.compile(r"(    override func mouseMoved\(with event: NSEvent\) [{]\n)"),
         lambda m: m.group(1) + "        padGIFStar.pointerMoved(to: convert(event.locationInWindow, from: nil))\n"),
        (re.compile(r"(    override func mouseExited\(with event: NSEvent\) [{]\n)"),
         lambda m: m.group(1) + "        padGIFStar.hide()\n"),
        # The swipe's pan cancels the touch, and the bridge delivers a cancel as a release that would open the attachment under the finger.
        (re.compile(r"(    override func mouseUp\(with event: NSEvent\) [{]\n)"),
         lambda m: m.group(1) + "        if padSwipe.isSwiping { pressedActivationTarget = nil; textSelectionGesture = nil; return }\n"),
        # A finger's sideways drag is a reply swipe or the sidebar, which take it only after it has begun selecting text.
        (re.compile(r"guard let gesture = textSelectionGesture else [{]\n            super[.]mouseDragged"),
         "guard let gesture = textSelectionGesture, UIDevice.current.userInterfaceIdiom != .phone else {\n            super.mouseDragged"),
    ],
    # The swiped message itself slides with the finger, so the reply plainly comes from that row.
    # Setting bounds on a UIView resizes its coordinate space without scaling what it holds, so the shrunk controls are transformed.
    "NativeTimelineInlinePlayer.swift": [
        (re.compile(r"( *)scaler[.]frame = bounds\n *scaler[.]bounds[.]size = (CGSize[(][^\n]*[)])\n"),
         lambda m: f"{m.group(1)}scaler.transform = .identity\n{m.group(1)}scaler.bounds = CGRect(origin: .zero, size: {m.group(2)})\n"
                   f"{m.group(1)}scaler.center = CGPoint(x: bounds.midX, y: bounds.midY)\n{m.group(1)}scaler.transform = CGAffineTransform(scaleX: scale, y: scale)\n"),
    ],
    "NativeTimelineCanvasDrawing.swift": [
        # Real glass under a reply bubble: each row reports where its bubbles sit as it is rasterised,
        # and the canvas reconciles the glass views after every paint.
        (re.compile(r'(        AppPerformanceSignposts[.]measureSync\("TimelineRowRaster"\) [{]\n)'),
         lambda m: m.group(1) + "            PadReplyGlass.begin()\n"),
        (re.compile(r"(        flippedGraphics[.]flushGraphics\(\)\n)"),
         lambda m: "        PadReplyGlass.commit(item.identifier)\n" + m.group(1)),
        (re.compile(r"(            drawTimeline\(in: dirtyRect\)\n        [}]\n)"),
         lambda m: m.group(1) + "        scheduleReplyGlass()\n"),
        # A row painted straight to the canvas while scrolling has no bitmap to rasterise, so it reports its bubbles
        # too; otherwise a changed layout keeps the glass at the row's old geometry until it is next rasterised.
        (re.compile(r'(            AppPerformanceSignposts[.]measureSync\("TimelineLiveScrollDirectPaint"\) [{]\n)(.*?\n)(            [}]\n)', re.S),
         lambda m: m.group(1) + "                PadReplyGlass.begin()\n" + m.group(2) + "                PadReplyGlass.commit(item.identifier, originY: rowFrame.minY)\n" + m.group(3)),
        # A phone's layer past the GPU texture limit renders blank or in torn slices while scrolling, so the
        # timeline paints through a viewport-sized surface, as the member list does.
        (re.compile(r"    override func draw\(_ dirtyRect: NSRect\) [{]\n        AppPerformanceSignposts[.]measureSync\(\"TimelineCanvasDraw\"\)"),
         lambda m: """    override func didMoveToWindow() {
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
        AppPerformanceSignposts.measureSync("TimelineCanvasDraw")"""),
        # Moving the window keeps document coordinates, so the viewport surface's pixels stay valid and it
        # repaints only what newly scrolls in; invalidating it all would redraw every screen on the main thread.
        (re.compile(r"(self[.]bounds = bounds\n)(?: *//[^\n]*\n)* *needsDisplay = true\n"), lambda m: m.group(1)),
        (re.compile(r"(        for index in displayedRows [{]\n            let rowFrame = rowFrame\(at: index\)\n)"),
         lambda m: m.group(1) + """            let padSwipeContext = NSGraphicsContext.current?.cgContext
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
"""),
    ],
    "NativeTimelineCanvasView.swift": [
        (re.compile(r"(    var actions: NativeTimelineRowActions[?]\n)"), lambda m: m.group(1) + "    let padSwipe = PadTimelineSwipe()\n    let padGIFStar = PadGIFFavoriteStar()\n    let padReactionPress = PadReactionPress()\n    lazy var viewportBacking: NSViewportBackingView = {\n        let backing = NSViewportBackingView(frame: .zero)\n        backing.drawContent = { [weak self] rect in self?.drawTimelineCanvas(rect) }\n        backing.drawsAsynchronously = { MetalFeature.timeline.isEnabled }\n        return backing\n    }()\n"),
        (re.compile(r"(( *)super[.]init\(frame: frameRect\)\n)"), lambda m: m.group(1) + m.group(2) + "padSwipe.attach(to: self)\n" + m.group(2) + "padGIFStar.attach(to: self)\n" + m.group(2) + "attachMessageEntities()\n"),
        (re.compile(r"mediaViewerHost[.]translatesAutoresizingMaskIntoConstraints = false"), "mediaViewerHost.translatesAutoresizingMaskIntoConstraints = true"),
        (re.compile(r"\n *pressureConfiguration = NSPressureConfiguration\([^\n]*"), ""),
    ],
    # NSLayoutManager's storage is optional on both platforms, unlike UITextView's.
    "ComposerLayoutManager.swift": [
        (re.compile(r"\btextStorage\b"), "textStorage__KEEP"),
    ],
    "ForumPostPreviewText.swift": [
        (re.compile(r"let resolved = NSColor\(cgColor: color[.]cgColor\)"), "let resolved = Optional(NSColor(cgColor: color.cgColor))"),
    ],
    "ForumSearchField.swift": [
        (re.compile(r"\bcontrol[.]stringValue = "), "(control as? NSTextField)?.stringValue = "),
    ],
    "DiscordLaunchIcon.swift": [
        (re.compile(r"var transform = AffineTransform\(translationByX: frame[.]minX, byY: frame[.]minY\)\s*transform[.]scale\(scale\)"),
         "let transform = CGAffineTransform(translationX: frame.minX, y: frame.minY).scaledBy(x: scale, y: scale)"),
        (re.compile(r"shape[.]transform\(using: transform\)"), "shape.apply(transform)"),
    ],
    # UIKit's text tables use different edge names and cannot be subclassed to draw,
    # so code blocks and quotes take plain fills and borders in the document viewer.
    "MarkdownDocumentLayout.swift": [
        (re.compile(r"\btextStorage\b"), "textStorage__KEEP"),
        (re.compile(r"[.]absoluteValueType"), ".absolute"),
        (re.compile(r"[.]percentageValueType"), ".percentage"),
        (re.compile(r"[.]fixedLayoutAlgorithm"), ".fixed"),
        (re.compile(r", edge: [.](min|max)([XY])\)"), lambda m: f", rectEdge: .{m.group(1)}{m.group(2)}Edge)"),
        (re.compile(r", edge: edge\)"), ", rectEdge: edge)"),
        (re.compile(r"\[NSRectEdge[.]min([XY]), [.]max([XY])\]"), lambda m: f"[CGRectEdge.min{m.group(1)}Edge, .max{m.group(2)}Edge]"),
        (re.compile(r"setBorderColor\([.]separatorColor, for: [.]minY\)"), "setBorderColor(.separatorColor, rectEdge: .minYEdge)"),
        (re.compile(r"override func drawBackground\(\s*withFrame"), "func drawBackground(\n        withFrame"),
        # Drawing inline code chrome re-enters TextKit 1 mid-draw on iOS and crashed the
        # release notes that contain inline code, so UIKit draws it as a text background.
        (re.compile(r"    override func drawBackground\(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint\) [{].*?\n    [}]\n\n", re.S), ""),
        (re.compile(r"(block[.]setWidth\(px\(8\) [+] 1, type: [.]absolute, for: [.]padding\))"),
         lambda m: m.group(1) + "\n        block.backgroundColor = NativeTimelineRowPainter.discordCodeBackgroundColor"),
        (re.compile(r"(block[.]setWidth\(px\(16\), type: [.]absolute, for: [.]padding, rectEdge: [.]minXEdge\))"),
         lambda m: m.group(1) + "\n        block.setWidth(px(4), type: .absolute, for: .border, rectEdge: .minXEdge)\n        block.setBorderColor(.tertiaryLabel, rectEdge: .minXEdge)"),
    ],
    "MarkdownDocumentText.swift": [
        (re.compile(r"textView[.]textStorage[.]flatMap"), "Optional(textView.textStorage).flatMap"),
        (re.compile(r"textView[.]scroll\(NSPoint\("), "textView.enclosingScrollView?.scroll(to: NSPoint("),
        (re.compile(r"(        if isInlineCode [{] attributes\[[.]discordMarkdownInlineCode\] = true)"),
         lambda m: m.group(1) + "; attributes[.backgroundColor] = NativeTimelineRowPainter.discordCodeBackgroundColor"),
    ],
    "NativeTimelineCanvasLinkContextMenu.swift": [
        (re.compile(r"\n *icon[.]size = NSSize\(width: 16, height: 16\)"), ""),
    ],
    # UIView already has `interactions`.
    "ForumBoardPointerInput.swift": [
        (re.compile(r"\binteractions\b"), "boardInteractions"),
    ],
    "ForumBoardPresentation.swift": [
        (re.compile(r"\binteractions\b"), "boardInteractions"),
    ],
    # macOS hangs these from the window's titlebar; iPadOS has none to reach, so the
    # same items sit over the window's top edge, on the toolbar's row.
    "WorkspaceTitlebar.swift": [
        # The actions' ViewThatFits measures as its widest row even when the narrow one shows, so the title reserved
        # room for buttons that were not there and sat against the leading controls instead of the screen's centre.
        # The title now reserves what the shown row actually takes.
        (re.compile(r"(nonisolated private final class IslandMeasurement: @unchecked Sendable [{]\n    var size = CGSize[.]zero\n)"),
         lambda m: m.group(1) + "    var usedWidth: CGFloat = 0\n"),
        (re.compile(r"(        var size: CGSize [{] measurement[.]size [}]\n)"),
         lambda m: m.group(1) + "        var usedWidth: CGFloat { measurement.usedWidth }\n"),
        (re.compile(r"        let ideal = content[.]sizeThatFits\([.]unspecified\)\n        guard ideal != measurement[.]size else [{] return [}]\n        measurement[.]size = ideal\n"),
         "        let ideal = content.sizeThatFits(.unspecified)\n        let used = content.sizeThatFits(proposal).width\n        guard ideal != measurement.size || used != measurement.usedWidth else { return }\n        measurement.size = ideal\n        measurement.usedWidth = used\n"),
        (re.compile(r"min\(views[.]actions[.]size[.]width, actionsLimit\) [*] \(1 - widening\)"),
         "min(views.actions.usedWidth > 0 ? views.actions.usedWidth : views.actions.size.width, actionsLimit) * (1 - widening)"),
        (re.compile(r"(    let showsSearch: Bool\n)"), lambda m: m.group(1) + "    var drawerOffset: CGFloat = 0\n    var drawerProgress: CGFloat = 0\n    var coveredByMediaViewer = false\n    var leadingBarItems = 1\n"),
        (re.compile(r"(        anchor[.]overlay[.]apply[(]groups, showsSearch: showsSearch, environment: context[.]environment[)]\n)"),
         lambda m: m.group(1) + "        // While the phone's search field is open the items stay hidden: seen through its glass they read as a ghost of the field.\n        // The media viewer hides the bar, but these items float above it, over the viewer's own buttons.\n        let alpha: CGFloat = (UIDevice.current.userInterfaceIdiom == .phone && (PadToolbarSearch.shared.isExpanded || coveredByMediaViewer)) ? 0 : 1 - drawerProgress\n        anchor.targetAlpha = alpha\n        // The items ride the conversation card as the drawer is dragged, and settle in its spring.\n        let transform = CGAffineTransform(translationX: drawerOffset, y: 0)\n        // Dragging tracks the finger; the drawer's own spring settles the items, and a modal fades them.\n        let isSpringing = context.transaction.animation != nil\n        let isDragging = drawerProgress > 0 && drawerProgress < 1 && !isSpringing\n        if isDragging { anchor.overlay.transform = transform; anchor.overlay.alpha = alpha } else if anchor.overlay.alpha != alpha || anchor.overlay.transform != transform {\n            UIView.animate(withDuration: isSpringing ? 0.35 : (alpha == 0 ? 0.15 : 0.06), delay: 0, usingSpringWithDamping: isSpringing ? 0.85 : 1, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { anchor.overlay.transform = transform; anchor.overlay.alpha = alpha }\n        }\n        anchor.overlay.isUserInteractionEnabled = drawerProgress == 0 && alpha > 0\n"),
        # Windows place their own columns; one shared geometry would move every window's toolbar.
        (re.compile(r"\n *WorkspaceColumnsGeometry[.]shared[.]observe\(self\)"), ""),
        (re.compile(r"static let shared = WorkspaceColumnsGeometry\(\)\n"),
         """private static let detached = WorkspaceColumnsGeometry()
    private static let byWindow = NSMapTable<NSWindow, WorkspaceColumnsGeometry>.weakToStrongObjects()

    static func forWindow(_ window: NSWindow?) -> WorkspaceColumnsGeometry {
        guard let window else { return detached }
        if let geometry = byWindow.object(forKey: window) { return geometry }
        let geometry = WorkspaceColumnsGeometry()
        byWindow.setObject(geometry, forKey: window)
        return geometry
    }
"""),
        (re.compile(r"let geometry = WorkspaceColumnsGeometry[.]shared\n"),
         "let geometry = WorkspaceColumnsGeometry.forWindow(window)\n        geometry.observe(self)\n"),
        (re.compile(r"WorkspaceColumnsGeometry[.]shared"), "WorkspaceColumnsGeometry.forWindow(window)"),
        # Items sit in the window's top safe area, and each is centered on the search field's line.
        (re.compile(r"^( *)host[.]sizingOptions = \[\]$", re.M),
         lambda m: f"{m.group(0)}\n{m.group(1)}host.safeAreaRegions = []\n{m.group(1)}host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]"),
        (re.compile(r"^( *)container[.]addSubview\(host[.]view\)$", re.M), lambda m: f"{m.group(0)}\n{m.group(1)}host.view.frame = container.bounds"),
        (re.compile(r"        let proposal = ProposedViewSize\(bounds[.]size\)\n.*?        let ideal = content[.]sizeThatFits\([.]unspecified\)\n", re.S),
         """        let ideal = content.sizeThatFits(.unspecified)
        let proposal = ProposedViewSize(width: bounds.width, height: ideal.height)
        let minX = isTrailing ? bounds.maxX - content.sizeThatFits(proposal).width : bounds.minX
        content.place(at: CGPoint(x: minX, y: bounds.midY), anchor: .leading, proposal: proposal)
"""),
        # A phone's conversation always begins at the screen's leading edge; a frame measured mid-layout left its items squeezed together.
        (re.compile(r"\n( +)span = conversation\n"),
         lambda m: f"\n{m.group(1)}span = convert(CGPoint(x: bounds.minX, y: 0), to: nil).x ... max(conversation.upperBound, convert(CGPoint(x: bounds.minX, y: 0), to: nil).x)\n"),
        # A side chat can open while the drawer still holds the card aside, and the card settling moves no column to report again;
        # side columns are placed against the conversation, which carried the same offset, so their items keep to the screen.
        (re.compile(r"\n(        )for id in order [{]\n( +)guard let views = groups\[id\] else [{] continue [}]\n"),
         lambda m: f"\n{m.group(1)}let columnShift = UIDevice.current.userInterfaceIdiom == .phone\n{m.group(1)}    ? convert(CGPoint(x: bounds.minX, y: 0), to: nil).x - (geometry.conversation?.lowerBound ?? 0) : 0" + m.group(0)),
        (re.compile(r"span = column[.]minX [.][.][.] column[.]maxX\n"), "span = column.minX + columnShift ... column.maxX + columnShift\n"),
        # A phone DM's call buttons and "»" need the room the title's reserve would take; the title truncates instead.
        # A phone centres the conversation's title on the screen, as far as the controls either side allow.
        (re.compile(r"(        let titleWidth = fills [?] filled [*] \(1 - widening\) [+] natural [*] widening : natural\n        setFrame\(of: views[.]title[.]container, CGRect\(\n            x: )inset,"),
         lambda m: m.group(1) + "!fills\n                ? min(max(inset, (views.title.container.superview?.convert(CGPoint(x: UIScreen.appBounds.midX, y: 0), from: nil).x ?? 0) - titleWidth / 2), width - actionsWidth - inset * 2 - titleWidth)\n                : inset,"),
        # A phone's pane is always full width: its title fills the room beside the actions, not the width it first had sliding in.
        (re.compile(r"let filled = isFullWidth [?] min\(available, views[.]paneTitleWidth [?][?] available\) : available\n"),
         "let filled = available\n"),
        (re.compile(r"let titleWidth = fills [?] filled [*] \(1 - widening\) [+] natural [*] widening : natural\n"),
         "let titleWidth = fills && UIDevice.current.userInterfaceIdiom != .phone ? filled * (1 - widening) + natural * widening : natural\n"),
        (re.compile(r"let actionsLimit = max\(0, width - inset [*] 3 - InterfaceScale[.]metric\(96\)\)"),
         "let actionsLimit = max(0, width - inset * 3 - InterfaceScale.metric(60))"),
        # A phone's pane reaches the screen's edge, where its actions keep the same inset as the search field.
        (re.compile(r"(            if !endsAtSearch [{] visibleMaxX = maxX [}] else [{] maxX = min\(maxX, bounds[.]maxX\) [}]\n)"),
         lambda m: m.group(1) + "            if id != WorkspaceTitlebar.conversationID { maxX -= 8 }\n"),
        # A phone's pane covers the conversation entirely; its own title must not show through the pane's glass.
        (re.compile(r"let alpha = leavingPaneAlphas\[id\] \?\? 1\n"),
         "let coveredByPane = UIDevice.current.userInterfaceIdiom == .phone && id == WorkspaceTitlebar.conversationID\n                && geometry.columns.contains { $0.id.hasPrefix(\"side-\") && !$0.isDeparting && $0.reveal > 0.5 }\n            let alpha = leavingPaneAlphas[id] ?? (coveredByPane ? 0 : 1)\n"),
        # In a narrow workspace a side chat covers the conversation rather than narrowing it.
        (re.compile(r"visibleMaxX = min\(span[.]upperBound, fullWidth[?][.]minX [?][?] [.]infinity\)"),
         lambda m: "let padCover = PadLayout.isNarrow(span.upperBound - span.lowerBound)\n                    ? geometry.columns.lazy.filter { $0.id.hasPrefix(\"side-\") }.map { $0.minX + columnShift }.min() : nil\n                visibleMaxX = min(span.upperBound, fullWidth?.minX ?? .infinity, padCover ?? .infinity)"),
        (re.compile(r"private func fadeSearch\(_ alpha: CGFloat\) [{].*?\n    [}]\n", re.S),
         """private func fadeSearch(_ alpha: CGFloat) {
        if PadToolbarSearch.shared.alpha != alpha { PadToolbarSearch.shared.alpha = alpha }
    }
"""),
        # UIHostingController's view is opaque by default; NSHostingController's is transparent.
        (re.compile(r"^( *)host[.]sizingOptions = \[\]$", re.M), lambda m: f"{m.group(0)}\n{m.group(1)}host.view.backgroundColor = .clear"),
        (re.compile(r"guard let titlebar = window[?][.]standardWindowButton\([.]closeButton\)[?][.]superview else [{].*?titlebar[.]addSubview\(overlay\)\n", re.S),
         # Deferred: adding the overlay while UIKit is still moving this view into the window throws a hierarchy exception.
         "DispatchQueue.main.async { [weak self] in self?.installOverlay() }\n"),
        (re.compile(r"(        let overlay = WorkspaceTitlebarView\(\)\n)"),
         lambda m: m.group(1) + """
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
"""),
        (re.compile(r"(        )anchor[.]overlay[.]apply\("), lambda m: f"{m.group(1)}anchor.installOverlay()\n{m.group(1)}anchor.overlay.leadingBarItems = leadingBarItems\n{m.group(1)}anchor.overlay.apply("),
        (re.compile(r"\n *// The toolbar re-hosts its search field, in fresh glass, whenever.*?for name in \[NSToolbar[^\n]*[{].*?\n        [}]\n", re.S), "\n"),
        (re.compile(r"    @objc private func toolbarItemsDidChange\(.*?\n    [}]\n", re.S), ""),
        (re.compile(r"    /// Where the window's own leading controls end in this view.*?private var measuredLeadingControlsMaxX: CGFloat [{].*?\n    [}]\n", re.S),
         "    /// The phone bar's leading buttons: the menu button, and in a thread its back button.\n    var leadingBarItems = 1\n\n"
         "    /// A thread's back button joins the menu button's glass, which widens by about 56 points.\n"
         "    private var leadingControlsMaxX: CGFloat { 68 + CGFloat(leadingBarItems - 1) * 56 }\n"),
        (re.compile(r"private var searchItemView: NSView[?] [{].*?\n    [}]\n", re.S), "private var searchItemView: NSView? { nil }\n"),
        (re.compile(r"private var searchFieldMinX: CGFloat[?] [{].*?\n    [}]\n", re.S),
         """private var searchFieldMinX: CGFloat? {
        let metrics = PadToolbarSearch.shared.metrics
        // A phone's search field expands over the row rather than moving the items beside it, so they keep
        // the room of its collapsed circle, whose size and place are fixed, however far it has opened.
        if UIDevice.current.userInterfaceIdiom == .phone { return PadToolbarSearch.shared.isVisible ? bounds.maxX - 16 - 44 : nil }
        return PadToolbarSearch.shared.isVisible && metrics.isValid ? bounds.maxX - metrics.trailingInset - metrics.fieldWidth : nil
    }
"""),
        (re.compile(r"translatesAutoresizingMaskIntoConstraints = false"), "translatesAutoresizingMaskIntoConstraints = true"),
        # UIKit presents only from a controller in its hierarchy, so the title's topic and member popovers showed nothing
        # until each island's host became a child of the window's root controller.
        (re.compile(r"(        func setContent\(_ content: AnyView\) [{])"),
         lambda m: "        func adopt(by parent: UIViewController?) {\n            guard host.parent !== parent else { return }\n            host.removeFromParent()\n            if let parent { parent.addChild(host); host.didMove(toParent: parent) }\n        }\n\n" + m.group(1)),
        (re.compile(r"(        var paneTitleWidth: CGFloat[?]\n)"),
         lambda m: m.group(1) + "        var islands: [Island] { [title, actions] + (fullWidthActions.map { [$0] } ?? []) }\n"),
        (re.compile(r"(                island[.]container[.]removeFromSuperview\(\)\n)"), lambda m: m.group(1) + "                island.adopt(by: nil)\n"),
        (re.compile(r"(            views[.]clip[.]removeFromSuperview\(\)\n)"), lambda m: m.group(1) + "            views.islands.forEach { $0.adopt(by: nil) }\n"),
        (re.compile(r"(        removeGroups [{] replaced[.]contains\(\$0\) [}]\n)"),
         lambda m: m.group(1) + "        for views in self.groups.values { views.islands.forEach { $0.adopt(by: window?.rootViewController) } }\n"),
        (re.compile(r"(        super[.]viewWillMove\(toWindow: newWindow\)\n)"),
         # A host that is already a child while its view changes windows throws a hierarchy exception, since the items
         # sit beside the root controller's view rather than in it: unparent before the move and adopt after it.
         lambda m: "        for views in groups.values { views.islands.forEach { $0.adopt(by: nil) } }\n" + m.group(1)
         + "    }\n\n    override func viewDidMoveToWindow() {\n        super.viewDidMoveToWindow()\n"
         + "        for views in groups.values { views.islands.forEach { $0.adopt(by: window?.rootViewController) } }\n"),
    ],
    # A phone dialog sits over the themed window, so it carries the theme rather than plain white.
    "SakuraCordWelcomeSequence.swift": [
        # Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        (re.compile(r"SakuraCordThemeStore[.]shared[.]activeTheme"), "SakuraCordGradientTheme.defaultTheme"),
    ],
    # The accent drives icons and tints, and the darkened text variant reads as near-black on a phone's light theme.
    "ThemeServices.swift": [
        # The background keeps the size it has without the keyboard, so the gradient stays put while the keyboard rises.
        (re.compile(r"(struct SakuraCordThemeBackground: View [{].*?    var body: some View [{]\n)(        if themeStore[.]usesSystemSurface [{].*?\n        [}]\n)(    [}]\n)", re.S),
         lambda m: m.group(1) + "        Group {\n" + m.group(2) + "        }\n        .ignoresSafeArea(.keyboard)\n" + m.group(3)),
        # A chosen accent tints controls without touching the theme's gradient.
        (re.compile(r"(func accentNSColor\(\) -> NSColor [{]\n)"),
         lambda m: m.group(1) + "        if let accent = PadAccentStore.shared.choice.uiColor { return accent }\n"),
        (re.compile(r"(            let source = SakuraCordThemeRGB\(\n                hue: accentColor[.]hue,\n                saturation: accentColor[.]saturation,\n                brightness: 0[.]82\n            \)\n)            return NSColor\(theme[.]readableForeground\(source, for: themeAppearance\)\)"),
         lambda m: m.group(1) + "            return NSColor(source)"),
    ],
    # Glass drawn as a background view joins the panel's glass container and covers the panel's content.
    "WindowModalPanel.swift": [
        (re.compile(r"return background\(Color\(nsColor: [.]windowBackgroundColor\), in: shape\)"),
         "return background(Color.clear, in: shape)\n            .glassEffect(.regular, in: shape)"),
        # Moves the surface and its glass together; offsetting only a modal's content left its glass behind (#172).
        # The backdrop goes behind the padding so it still dims, and dismisses, behind the keyboard.
        (re.compile(r"\n *WindowModalBackdrop\(dismiss: [{] context\(\) [}]\)\n"), "\n"),
        (re.compile(r"\n( *)[.]focusable\(\)[.]focusEffectDisabled\(\)[.]accessibilityAddTraits\([.]isModal\)"),
         lambda m: f"\n{m.group(1)}.modifier(PadModalKeyboardAvoidance())"
                   f"\n{m.group(1)}.background {{ WindowModalBackdrop(dismiss: {{ context() }}) }}{m.group(0)}"),
        # A tall modal (Forward) filled the whole window, running under the header pills and over the composer; it keeps clear of both.
        (re.compile(r"(height: max\(0, geometry[.]size[.]height - InterfaceScale[.]metric\(48\) - \(title == nil [?] 0 : InterfaceScale[.]metric\(56\)\))\)"),
         lambda m: m.group(1) + " - (2 * (PadSafeArea.top + 60)))"),
    ],
    "WindowModalOverlay.swift": [
        (re.compile(r"override func resize\(withOldSuperviewSize"), "func resize(withOldSuperviewSize"),
    ],
    # iPadOS has no static code API and no way to run a downloaded app.
    "PRBuildRecovery.swift": [
        (re.compile(r"\n *var code: SecStaticCode[?].*?signatureVerificationFailed\(validationStatus\)\n\s*[}]", re.S), ""),
    ],
    "WindowModalCoordinator.swift": [
        # A hosting view can't take focus here, which would leave it with the composer.
        (re.compile(r"^( *)window[.]makeFirstResponder\(host\)$", re.M), r"\g<1>window.firstResponder?.resignFirstResponder()\n\g<1>window.makeFirstResponder(host)"),
        (re.compile(r"\(responder as[?] NSText\)[.]flatMap [{][^\n]*?[}] [?][?] "), ""),
    ],
    # These views are placed by frame; UIKit would otherwise leave them to Auto Layout.
    # Three sticker tiles are wider than a phone-width picker.
    # A phone has no hardware keyboard to bind, so the shortcuts page is left out of the sidebar and search.
    # It stays in the catalog, which settings import and export look its title up in.
    "SettingsCatalog+SoftwareUpdates.swift": [
        # Search lists only what the iOS page has: the Mac's Sparkle, release-track and pull request controls
        # would open the page with nothing to point at. Their IDs stay defined for settings export and import.
        (re.compile(r"(static let softwareUpdatesControls: \[SettingsControlMetadata\] = \[\n).*?(\n    \]\n)", re.S),
         lambda m: m.group(1) + """        control(
            .checkForUpdates,
            page: .softwareUpdates,
            section: .softwareUpdates,
            label: "Check for Updates",
            help: "Look for a newer SakuraCord release on GitHub.",
            keywords: ["update now", "new version", "release"],
            scope: .appWideLocal,
            persistence: .notApplicable,
            reset: .notApplicable
        ),""" + m.group(2)),
        (re.compile(r'[.]softwareUpdates, group: [.]sakuraCord, title: "Updates",'), '.softwareUpdates, group: .preferences, title: "Update and Sign",'),
        (re.compile(r'help: "Manage signed SakuraCord update checks, downloads, and release tracks[.]",\n        keywords: \[[^\]]*\]'),
         'help: "Update SakuraCord, re-sign it before it expires, and read release notes.",\n'
         '        keywords: ["update", "release", "version", "changelog", "release notes", "sign", "re-sign", "signer", "Apple ID", "pairing file", "SideStore", "AltStore", "expire"]'),
    ],
    "SettingsCatalog+Experiments.swift": [
        # The phone's Experimental page holds the toggle, so search opens it there and the Mac's Experiments page is not listed.
        (re.compile(r"page: [.]experiments, section"), "page: .experimental, section"),
    ],
    "SettingsCatalog.swift": [
        (re.compile(r"\n        experimentsPage,\n"), "\n"),
        # Update and Sign sits under General, above Appearance (the interface page), rather than near the end.
        (re.compile(r"\n        softwareUpdatesPage,\n"), "\n"),
        (re.compile(r"(\n        generalPage,\n)"), lambda m: m.group(1) + "        softwareUpdatesPage,\n"),
        (re.compile(r"pages[.]filter [{] [$]0[.]group == group [}]"), "pages.filter { $0.group == group && $0.id != .keyboardShortcuts }"),
        (re.compile(r"(\n    case about\n)"), lambda m: "\n    case liveActivities\n    case appIntents\n    case experimental" + m.group(1)),
        (re.compile(r"(\n        voiceVideoPage,\n)"), lambda m: m.group(1) + """        page(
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
            keywords: ["Rust", "networking", "beta", "network stack", "experimental", "labs", "Focus", "Do Not Disturb", "status", "typing", "typing indicator", "avatars", "Metal", "GPU", "hardware acceleration", "animations", "profile effects", "decorations"]
        ),
"""),
    ],
    "DirectMessageInboxView.swift": [
        (re.compile(r"(        List\(selection: [$]selection\) [{]\n)"), lambda m: m.group(1) + "            PadFriendActivityRow(model: model)\n"),
        (re.compile(r"(\n( +)[.]tag\(DirectMessageSidebarSelection[.](?:friends|messageRequests)\)\n +[.]pointerStyle\([.]link\)\n)"),
         lambda m: m.group(1) + m.group(2) + ".listRowBackground(Color.clear)\n"),
        # The special rows mark selection by weight and colour alone; the capsule is for channels.
        (re.compile(r"(        [.]mentionBadgeMotion\(count\)\n)"), lambda m: m.group(1) + "        .padSelectedRow(false)\n"),
        (re.compile(r"([}] header: [{]\n\s+Text\(\"Direct Messages\"\))"), lambda m: m.group(1) + ".padSectionHeaderPill()"),
        (re.compile(r"(                    [.]tag\(DirectMessageSidebarSelection[.]channel\(channel[.]id\)\)\n                    [.]pointerStyle\([.]link\)\n)"),
         lambda m: m.group(1) + "                    .listRowBackground(Color.clear)\n                    .padSelectedRow(false)\n"),
        (re.compile(r"(        [.]padding\([.]top, ChatChromeMetrics[.]channelListTopPadding\)\n        )[.]clipped\(\)"), lambda m: m.group(1) + ".padSidebarContentClip(Rectangle())"),
        (re.compile(r"(        [.]padSidebarContentClip\(Rectangle\(\)\)\n)"), lambda m: m.group(1) + "        .padListEdgeBlur(bottom: bottomContentInset)\n"),
        (re.compile(r"[.]listStyle[(][.]sidebar[)]"), ".padSidebarListStyle()"),
    ],
    "SettingsViewState.swift": [
        (re.compile(r"(        [}]\n)        return entries\n"), lambda m: m.group(1) + "        return entries.filter { $0.result.destination.page != .keyboardShortcuts }\n"),
    ],
    # Fixed popover widths wider than a phone clip their content at the screen edge.
    "WorkspaceNavigationOverlay.swift": [
        # On a phone the switcher sits near the top, above the keyboard, and springs down out of it.
        (re.compile(r"( *)QuickSwitcherView\(model: model, animationState: animationState\)\n"),
         lambda m: f"""{m.group(1)}if UIDevice.current.userInterfaceIdiom == .phone {{
{m.group(1)}    QuickSwitcherView(model: model, animationState: animationState)
{m.group(1)}        .scaleEffect(animationState.isVisible ? 1 : 0.9, anchor: .top)
{m.group(1)}        .offset(y: animationState.isVisible ? 0 : -24)
{m.group(1)}        .opacity(animationState.isVisible ? 1 : 0)
{m.group(1)}        .blur(radius: animationState.isVisible ? 0 : 8)
{m.group(1)}        .animation(.spring(duration: 0.35, bounce: 0.2), value: animationState.isVisible)
{m.group(1)}        .padding(.top, PadSafeArea.top + 8)
{m.group(1)}        .frame(maxHeight: .infinity, alignment: .top)
{m.group(1)}}} else {{
{m.group(1)}    QuickSwitcherView(model: model, animationState: animationState)
{m.group(1)}}}
"""),
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(570\)"), "frame(width: min(InterfaceScale.metric(570), UIScreen.appBounds.width - 24)"),
    ],
    "MessagePeoplePopover.swift": [
        (re.compile(r"CGSize\(width: InterfaceScale[.]metric\(540\)"), "CGSize(width: min(InterfaceScale.metric(540), UIScreen.appBounds.width - 24)"),
        # A sidebar wider than the people column beside it, like a poll's answers on a phone, sits above
        # them instead; a reaction's narrow emoji sidebar stays beside them at every Interface size (#172).
        (re.compile(r"(\n    var sidebarWidth: CGFloat = 220\n)"),
         lambda m: m.group(1) + "    private var stacksSidebar: Bool {\n        UIDevice.current.userInterfaceIdiom == .phone && InterfaceScale.metric(sidebarWidth) * 2 > MessagePeoplePopoverLayout.size.width\n    }\n"),
        (re.compile(r"( *)HStack\(spacing: 0\) [{]\n( *ScrollView\(\.vertical\) [{])"),
         lambda m: f"{m.group(1)}(stacksSidebar ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))) {{\n{m.group(2)}"),
        (re.compile(r"[.]frame\(width: InterfaceScale[.]metric\(sidebarWidth\)\)"),
         ".frame(width: stacksSidebar ? nil : InterfaceScale.metric(sidebarWidth), height: stacksSidebar ? InterfaceScale.metric(130) : nil)"),
    ],
    # The keyboard that search focus raises takes most of a phone, leaving the list a few rows beside the note and buttons.
    "ForwardMessageOverlay.swift": [
        (re.compile(r"            await Task[.]yield[(][)]\n            focus = [.]search\n"), "            await Task.yield()\n"),
    ],
    "ForwardDestinationModels.swift": [
        # Fixed widths from the Mac overflow a phone-width screen.
        (re.compile(r"static var width: CGFloat [{] InterfaceScale[.]metric\(480\) [}]"), "static var width: CGFloat { min(InterfaceScale.metric(480), UIScreen.appBounds.width - 24) }"),
    ],
    "MessageSearchPanelView.swift": [
        # Fixed widths from the Mac overflow a phone-width screen.
        (re.compile(r"contentWidth: CGFloat [{] InterfaceScale[.]metric\(464\) [}]"), "contentWidth: CGFloat { min(InterfaceScale.metric(464), UIScreen.appBounds.width - 24) }"),
    ],
    # On a phone the results cover the conversation, so a jump landed out of sight; backing out through
    # the sidebar then reopened the channel at its newest messages instead of the result (#175).
    "AppModelWorkspaceNavigation.swift": [
        (re.compile(r"(            isKnownThread: isGuildThreadResult,\n            fullWidthThread: true\n        \)\n)"),
         lambda m: m.group(1) + "        if UIDevice.current.userInterfaceIdiom == .phone { dismissMessageSearch() }\n"),
    ],
    "AccountSwitcherView.swift": [
        # On a phone the card takes the sheet's width and sits under the close button, instead of floating in a sea of padding.
        (re.compile(r"[.]padding[(][.]horizontal, InterfaceScale[.]metric\(34\)\)\n( +)[.]padding[(][.]vertical, InterfaceScale[.]metric\(72\)\)\n +[.]frame[(]maxWidth: [.]infinity, minHeight: geometry[.]size[.]height[)]"),
         lambda m: ".padding(.horizontal, 12)\n" + m.group(1) + ".padding(.vertical, 72)\n" + m.group(1) + ".frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)"),
        # The current account has no button, and its reserved width left the name no room on a phone.
        (re.compile(r"(            [}] else if isActive [{]\n)                Color[.]clear\n                    [.]frame\(width: InterfaceScale[.]metric\(78\), height: 1\)\n                    [.]accessibilityHidden\(true\)\n"), lambda m: m.group(1) + "                EmptyView()\n"),
        # Fixed widths from the Mac overflow a phone-width screen.
        (re.compile(r"frame\(minWidth: InterfaceScale[.]metric\(860\), minHeight: InterfaceScale[.]metric\(600\)\)"), "frame(minWidth: min(InterfaceScale.metric(860), UIScreen.appBounds.width - 24), minHeight: min(InterfaceScale.metric(600), UIScreen.appBounds.height))"),
    ],
    "MediaViewerAudio.swift": [
        # Fixed widths from the Mac overflow a phone-width screen.
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(540\)\)"), "frame(width: min(InterfaceScale.metric(540), UIScreen.appBounds.width - 24))"),
    ],
    "VoiceAudioSettingsSection.swift": [
        # Fixed widths from the Mac overflow a phone-width screen; the meter takes the row's width and the test button sits under it.
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(520\), height: InterfaceScale[.]metric\(16\)\)"), "frame(maxWidth: .infinity).frame(height: InterfaceScale.metric(16))"),
        (re.compile(r"        HStack\(spacing: InterfaceScale[.]metric\(12\)\) [{]\n            VoiceMicrophoneLevelMeter\(tests: tests\)\n            Spacer\(minLength: InterfaceScale[.]metric\(12\)\)\n"),
         "        VStack(alignment: .leading, spacing: InterfaceScale.metric(12)) {\n            VoiceMicrophoneLevelMeter(tests: tests)\n"),
        # LabeledContent stacks the slider and its percentage unevenly on a phone; the title and value share a line above the slider.
        (re.compile(r"        LabeledContent [{]\n            Slider\(value: [$]volume, in: 0 [.][.][.] 2\) [{]\n                Text\(title, bundle: #bundle\)\n            [}]\n            [.]labelsHidden\(\)\n            [.]tint\(SakuraCordAccentColor[.]color\)\n            Text\(volume, format: [.]percent[.]precision\([.]fractionLength\(0\)\)\)\n                [.]monospacedDigit\(\)\n                [.]foregroundStyle\([.]secondary\)\n                [.]frame\(width: InterfaceScale[.]metric\(46\), alignment: [.]trailing\)\n        [}] label: [{]\n            Text\(title, bundle: #bundle\)\n        [}]\n"),
         """        VStack(alignment: .leading, spacing: 4) {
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
"""),
    ],
    "ProfileNameStylePicker.swift": [
        # Fixed widths from the Mac overflow a phone-width screen.
        (re.compile(r"CGSize\(width: InterfaceScale[.]metric\(380\)"), "CGSize(width: min(InterfaceScale.metric(380), UIScreen.appBounds.width - 24)"),
    ],
    "SkeletonShimmer.swift": [
        # Every placeholder shape masks its own sweeping layer; on a phone those offscreen passes over the glass stutter.
        (re.compile(r"content[.]environment\(\\[.]skeletonShimmerEnabled, !reduceMotion\)"),
         r"content.environment(\\.skeletonShimmerEnabled, false)"),
    ],
    "ExpandedProfileView.swift": [
        # A phone's profile card already shows the profile; expanding it opens the widget board it can't fit beside it.
        (re.compile(r"(            [}] else [{]\n)(                expandedContent\n            [}])"),
         lambda m: "            } else if UIDevice.current.userInterfaceIdiom == .phone {\n                phoneWidgets\n" + m.group(1) + m.group(2)),
        (re.compile(r"(    @ViewBuilder\n    private var widgetBoard: some View [{])"),
         lambda m: """    private var phoneWidgets: some View {
        widgetBoard
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                HoverCloseButton(help: "Close Profile", accessibilityIdentifier: "expanded-profile-close") { modal?() }
                    .padding(InterfaceScale.metric(10))
            }
            .environment(\\.profileCosmeticPolicy, model.cosmeticPolicy)
            .windowModalSize(width: 820, height: 720)
            .windowModal(item: $selectedGame) { game in
                ProfileGameView(model: model, game: game)
            }
    }

""" + m.group(1)),
    ],
    # containerShape needs a RoundedRectangle; __KEEP stops the global concentric rule.
    # Inside a padded card, concentric corners shrink by the padding to nothing, which squared the answer rows.
    "OnboardingQuestion.swift": [
        (re.compile(r"RoundedRectangle\(cornerRadius: "), "RoundedRectangle__KEEP(cornerRadius: "),
    ],
    "GuildCustomizationView.swift": [
        (re.compile(r"(let shape = )RoundedRectangle\(cornerRadius: "), lambda m: m.group(1) + "RoundedRectangle__KEEP(cornerRadius: "),
    ],
    "InboxPopoverView.swift": [
        # A large segmented control overfills a phone-width popover.
        (re.compile(r"(        [.]pickerStyle\()[.]tabs\)\n        [.]controlSize\([.]large\)"), lambda m: m.group(1) + ".segmented)\n        .controlSize(.regular)\n        .glassEffect(.regular.interactive(), in: Capsule())"),
        # A phone shows mentions as swipeable cards; Unread keeps the timeline for its events, forums and group headers.
        (re.compile(r"(        [}] else [{]\n)(            NativeMessageTimelineView\(\n                model: model, conversation: [.]inbox)"),
         lambda m: "        } else if inbox.tab == .mentions, UIDevice.current.userInterfaceIdiom == .phone {\n            PadInboxMentionCards(model: model)\n" + m.group(1) + m.group(2)),
        (re.compile(r"                systemImage: inbox[.]tab == [.]mentions [?] \"at\" : \"tray\",\n                description: nil"),
         '                systemImage: inbox.tab == .mentions ? "at" : "checkmark.circle",\n                description: Text(inbox.tab == .mentions ? "When someone mentions you, it shows up here." : "New messages in your servers and DMs show up here.")'),
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(460\)"), "frame(width: min(InterfaceScale.metric(460), UIScreen.appBounds.width - 24)"),
    ],
    "PinnedMessagesPopoverView.swift": [
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(440\)"), "frame(width: min(InterfaceScale.metric(440), UIScreen.appBounds.width - 24)"),
    ],
    "ThreadBrowserPopoverView.swift": [
        # On a phone it fills its sheet; a fixed height taller than the sheet pushes the search header off the top.
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(440\), height: InterfaceScale[.]metric\(560\)\)"),
         "frame(width: nil, height: nil)"),
        # A touch keyboard covers half the list, so search waits for a tap instead of opening it.
        (re.compile(r"(        [.]task [{]\n            await Task[.]yield\(\)\n            )isSearchFocused = true"),
         lambda m: m.group(1) + "isSearchFocused = UIDevice.current.userInterfaceIdiom != .phone"),
    ],
    "InboxScheduledEventView.swift": [
        # A phone's own version is in PadEventDetails.swift.
        (re.compile(r"struct InboxEventDetailsView: View [{]\n.*?\n[}]\n\n", re.S), ""),
    ],
    # The horizontal day strip would otherwise size the modal to every day; the time row and its buttons are sized for a Mac.
    "ScheduleMessageView.swift": [
        (re.compile(r"([.]padding\(InterfaceScale[.]metric\(24\)\)\n)(        [.]task [{] await perform [{] messages)"),
         lambda m: m.group(1) + "        .frame(width: min(InterfaceScale.metric(440), UIScreen.appBounds.width - 24))\n" + m.group(2)),
        (re.compile(r"size: InterfaceScale[.]metric\(56\)"), "size: InterfaceScale.metric(44)"),
        (re.compile(r"width: InterfaceScale[.]metric\(64\), height: InterfaceScale[.]metric\(64\)"), "width: InterfaceScale.metric(52), height: InterfaceScale.metric(52)"),
    ],
    "EditMessageView.swift": [
        (re.compile(r"frame\(width: InterfaceScale[.]metric\(480\)"), "frame(width: min(InterfaceScale.metric(480), UIScreen.appBounds.width - 24)"),
    ],
    "StickerPickerView.swift": [
        # On a phone the picker fills its bottom sheet instead of sitting in a fixed-size popover.
        (re.compile(r"[.]frame\(width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric\(420\)\)"),
         ".frame(maxWidth: .infinity, maxHeight: .infinity)"),
        (re.compile(r"static let columns = 3"),
         "static var columns: Int { max(2, min(3, Int((ChatChromeMetrics.emojiPickerWidth - 70) / 148))) }"),
    ],
    "ChannelSidebarView.swift": [
        # A server's banner tops its channel list, as in Discord's own phone app.
        (re.compile(r"(    let guildID: GuildID[?]\n)(    var customizationTitle: String = )"),
         lambda m: m.group(1) + "    let bannerURL: URL?\n" + m.group(2)),
        (re.compile(r"(                            guildID: guild[?][.]id,\n)(                            customizationTitle: )"),
         lambda m: m.group(1) + "                            bannerURL: guild?.bannerURL,\n" + m.group(2)),
        (re.compile(r"(        List[(]selection: [$]selection[)] [{]\n)"),
         lambda m: m.group(1) + """            if let bannerURL = input.bannerURL {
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
"""),
        # A phone's category pill spans the sidebar, so its chevron sits at the trailing edge instead of leaving the pill empty.
        (re.compile(r"(                            Text\(name\)\n)(                            Image\(systemName: isExpanded \? \"chevron[.]down\" : \"chevron[.]right\"\)\n.*?\n.*?\n)                            Spacer\(minLength: 0\)\n"),
         lambda m: m.group(1) + "                            Spacer(minLength: 0)\n" + m.group(2)),
        # The card must keep its profile until it has slid away, or it collapses the moment it starts closing.
        (re.compile(r"(            guard !isPresented, let profileRequestID else [{] return [}]\n)            model[.]dismissContextualProfile[(]requestID: profileRequestID[)]\n            self[.]profileRequestID = nil\n"),
         lambda m: m.group(1) + "            Task {\n                try? await Task.sleep(for: .milliseconds(450))\n                guard !isYouPopoverPresented, self.profileRequestID == profileRequestID else { return }\n                model.dismissContextualProfile(requestID: profileRequestID)\n                self.profileRequestID = nil\n            }\n"),
        # The drawer covers the call's channel, so opening it from the voice panel also slides the drawer away.
        (re.compile(r"(                        voiceModel[.]navigate[(]to: channelID[)]\n)"),
         lambda m: m.group(1) + "                        withAnimation(.spring(duration: 0.35, bounce: 0.12)) { PadLayout.forModel(voiceModel).drawerIsOpen = false }\n"),
        # The list's own divider and row padding would cut the thread branch between two threads of one channel.
        (re.compile(r"( *)([.]tag\(GuildSidebarSelection[.]thread\(row[.]id\)\))\n"),
         lambda m: f"{m.group(1)}{m.group(2)}\n{m.group(1)}.listRowSeparator(.hidden)\n{m.group(1)}.listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 20))\n"),
        # Switching between Messages and a server swaps the whole list, so it crossfades rather than cutting.
        (re.compile(r"(            [.]zIndex\(1\)\n        [}]\n)(        [.]font\([.]interfaceSystem\(size: InterfaceTypographyMetrics[.]interfaceTextSize\)\))"),
         lambda m: m.group(1) + "        .animation(.easeInOut(duration: 0.22), value: guild == nil)\n" + m.group(2)),
        # A phone's glass category pills already set the page rows apart, so the divider only draws a stray line.
        (re.compile(r"(            if )(input[.]hasGuide \|\| input[.]hasCustomization \{\n                Divider\(\))"), lambda m: m.group(1) + "UIDevice.current.userInterfaceIdiom != .phone, " + m.group(2)),
        # Page rows and their divider take the sidebar's themed background, as the channel rows do, instead of the list's white.
        (re.compile(r"(        [.]tag\(GuildSidebarSelection[.]page\(page\)\)\n)"), lambda m: m.group(1) + "        .padding(.horizontal, 16)\n        .listRowBackground(Color.clear)\n"),
        (re.compile(r"(                    [.]listRowInsets\(EdgeInsets\(\)\)\n)(                    [.]selectionDisabled\(\)\n)"), lambda m: m.group(1) + "                    .listRowBackground(Color.clear)\n" + m.group(2)),
        # The list reports no change for the row already selected, so picking the channel a server switch restored closes the drawer here.
        (re.compile(r"(        [.]mentionBadgeMotion\(channel[.]mentionCount\)\n)"), lambda m: m.group(1) + "        .padSelectedRow(isSelected)\n"
         "        .simultaneousGesture(TapGesture().onEnded { withAnimation(.spring(duration: 0.35, bounce: 0.12)) { PadLayout.forModel(model).drawerIsOpen = false } }, isEnabled: isSelected)\n"),
        (re.compile(r"        [.]clipShape\(SidebarContentClip\("), "        .padSidebarUnderBar()\n        .padSidebarContentClip(SidebarContentClip("),
        (re.compile(r"(        [.]padding\([.]top, ChatChromeMetrics[.]channelListTopPadding\)\n        )[.]clipped\(\)"), lambda m: m.group(1) + ".padSidebarContentClip(Rectangle())"),
        (re.compile(r"[.]stableMemberProfilePopover\(isPresented: [$]isYouPopoverPresented\)"), ".padProfileSheet(isPresented: $isYouPopoverPresented, frame: model.padProfileFrame(model.liveProfilePresentation(for: .contextual)))"),
        # The phone sidebar fills the screen, so the macOS content card's outline only draws a stray frame.
        (re.compile(r"(            [.]stroke\()Color\(nsColor: [.]separatorColor\)(, lineWidth: separatorLineWidth\))"),
         lambda m: m.group(1) + "Color.clear" + m.group(2)),
        # The phone's account panel sits on its own glass, so spacing sets it apart from the channels without a line.
        (re.compile(r"(        VStack\(spacing: InterfaceScale[.]metric\(4\)\) [{]\n)(            Divider\(\)\n                [.]padding\([.]horizontal, InterfaceScale[.]metric\(8\)\)\n                [.]padding\([.]bottom, InterfaceScale[.]metric\(4\)\)\n)"),
         lambda m: m.group(1) + "            if UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(2) + "            }\n"),
        # The first category under the server's page rows isn't a list Section, so it takes the same pill itself.
        (re.compile(r"(            [}] else if followsPageDestinations [{]\n                categoryHeader\n                    [.]font\([.]interface\([.]subheadline\)[.]weight\([.]semibold\)\))"),
         lambda m: m.group(1) + "\n                    .padSectionHeaderPill()"),
        (re.compile(r"(Section [{] channelRows [}] header: [{]\n\s+categoryHeader\n\s+[.]interfaceFontOverride\([.]interface\([.]subheadline\)[.]weight\([.]bold\)\))"),
         lambda m: m.group(1) + "\n                        .padSectionHeaderPill()"),
        # A phone's plain list paints opaque rows over the theme; macOS's sidebar rows are clear.
        (re.compile(r"(                    [)] [?][?] false\n                [)])\n(            [}]\n\n        [}]\n        [.]listStyle\([.]sidebar\))"),
         lambda m: m.group(1) + "\n                .listRowBackground(Color.clear)\n" + m.group(2)),
        (re.compile(r"[.]listStyle[(][.]sidebar[)]"), ".padSidebarListStyle(hasBanner: input.bannerURL != nil)"),
        # The Direct Messages list would open its remembered conversation as it appears on a phone, so it shows none selected until one is tapped.
        (re.compile(r"(    @State private var accountControlHeight: CGFloat = 0\n)"),
         lambda m: m.group(1) + "    @State private var hasChosenDirectMessage = UIDevice.current.userInterfaceIdiom != .phone\n"),
        (re.compile(r"(                    selection: directMessageSelection,\n                    bottomContentInset: accountControlHeight\n                [)]\n)"),
         lambda m: m.group(1) + "                .onAppear { hasChosenDirectMessage = false }\n"),
        (re.compile(r"(    private var directMessageSelection: Binding<DirectMessageSidebarSelection[?]> [{]\n        Binding[(]\n            get: [{]\n)"),
         lambda m: m.group(1) + "                guard hasChosenDirectMessage else { return nil }\n"),
        (re.compile(r"(            set: [{] newSelection in\n)(                switch newSelection [{]\n                case [.]friends:)"),
         lambda m: m.group(1) + "                if newSelection != nil { hasChosenDirectMessage = true; PadLayout.forModel(voiceModel).drawerIsOpen = false }\n" + m.group(2)),
        (re.compile(r"(                updateStatus: updateStatus\n            \)\n            [.]frame\(maxWidth: [.]infinity\)\n)(            [.]onGeometryChange)"),
         lambda m: m.group(1) + "            .padding(.bottom, PadSafeArea.bottom * 0.3)\n" + m.group(2)),
    ],
    "ChatDetailView.swift": [
        # The drawer card draws the wallpaper (PadDrawerCardBackground), so it fills the area under the keyboard as one image.
        (re.compile(r"\n *[.]background [{] ChatWallpaperLayer[(]model: model, channelID: channel[.]id[)] [}](?=\n *[.]overlay[(]alignment: [.]bottom[)] [{]\n *ConversationFooterHost)"), ""),
        # Secondary grey all but vanishes over a phone's bright wallpaper gradient, with no panel behind it.
        (re.compile(r"(Text\(typingState[.]presentation\(in: channelID\) [?][?] \" \"\)\n +[.]font\([.]interface\([.]caption\)\)\n +)[.]foregroundStyle\([.]secondary\)"),
         lambda m: m.group(1) + ".fontWeight(.medium)\n            .foregroundStyle(AnyShapeStyle(.primary.opacity(0.75)))"),
        # A phone's bar is too narrow for the notice and two buttons, so the buttons wrapped.
        (re.compile(r"(MessageRequestActions\(model: model, channel: channel\)\n *[.]controlSize\([.]small\))"), lambda m: m.group(1) + "\n                        .lineLimit(1)\n                        .fixedSize()"),
        # Short conversations sit on the footer, so their last line needs room above the bar.
        (re.compile(r"(measuredFooterHeight: floatingFooterHeight\n *\))"), lambda m: m.group(1) + " + 12"),
        (re.compile(r'"Accept this request to reply[.]"'), '"Accept to reply."'),
        (re.compile(r"(            [}] else [{]\n                composerSlot\n            [}]\n        [}])(\n    [}]\n\n    private var composerSlot)"),
         lambda m: m.group(1) + "\n        .padding(.bottom, clearsHomeIndicator ? PadSafeArea.bottom * 0.1 + 8 : 0)" + m.group(2)),
        (re.compile(r"(                        floatingFooterHeight = height\n                    [}]\n                [}]\n)"),
         lambda m: m.group(1) + "                .modifier(PadKeyboardGap())\n"),
        (re.compile(r"(private struct ChatDetailFooter: View [{]\n)"),
         lambda m: m.group(1) + "    @Environment(\\.padFooterClearsHomeIndicator) private var clearsHomeIndicator\n"
         + "    @AppStorage(PadTypingStyle.classicKey) private var classicTyping = false\n"),
        (re.compile(r"(if model[.]messageAppearance\(for: channel[.]id\) == [.]bubbles)( [{]\n *TypingBubbleIndicatorView)"),
         lambda m: m.group(1) + ", !classicTyping" + m.group(2)),
    ],
    # A side chat's column already keeps its content above the home indicator.
    "SideConversationPane.swift": [
        # The divider parts the pane from the conversation beside it; a phone's pane covers it and drew a line down the screen's edge.
        (re.compile(r"(\n( +)Divider\(\)\n +[.]ignoresSafeArea\([.]container, edges: [.]top\))"),
         lambda m: m.group(1) + f"\n{m.group(2)}    .opacity(0)"),
        (re.compile(r"(            case [.]voiceChat, [.]channelPreview:\n                ChatDetailView\(model: model\))\n"),
         lambda m: m.group(1) + "\n                    .environment(\\.padFooterClearsHomeIndicator, false)\n"),
    ],
    # iMessage's own scheme: a phone's sent bubbles are blue whatever the theme's accent is, and received ones gray.
    "NativeTimelineBubbleLayout.swift": [
        # The bubble style (SakuraCord, classic, iOS 26) sets the corner radius and the tail's shape.
        (re.compile(r"static var cornerRadius: CGFloat [{] InterfaceScale[.]metric[(]18[)] [}]"),
         "static var cornerRadius: CGFloat { InterfaceScale.metric(PadBubbleStyle.current.cornerRadius) }"),
        (re.compile(r"(        // Start where the straight outer edge meets the bottom corner[.]\n)"),
         lambda m: """        // Each tail replaces the body's rounded bottom corner, so it covers that whole corner.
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
""" + m.group(1)),
        # A one-character message gets a round bubble on a phone, as in Messages, rather than one wider than it is tall.
        (re.compile(r"let minimumWidth: CGFloat = InterfaceScale[.]metric[(]28[)]"),
         "let minimumWidth: CGFloat = PadBubbleStyle.current.minimumBubbleWidth(lineHeight: oneLineHeight) - horizontalPadding * 2"),
        (re.compile(r"return region[.]isOutgoing [?] [.]sakuraCordAccentColor : incomingFillColor"),
         "return region.isOutgoing ? NSColor(srgbRed: 0x58 / 255.0, green: 0x65 / 255.0, blue: 0xF2 / 255.0, alpha: 1) : incomingFillColor"),
        # Chrome lined up with the bubbles follows the phone's narrower gap in NativeTimelineMessageLayout.
        (re.compile(r"(            columnGap: )(MessageRowLayoutMetrics[.]columnGap[(]\n *timestampGutterWidth: NativeTimelineCompactTimestampMetrics[.]width[(]settings: settings[)]\n *[)])"),
         lambda m: m.group(1) + "UIDevice.current.userInterfaceIdiom == .phone ? MessageRowLayoutMetrics.avatarColumnGap : " + m.group(2)),
        # And the phone's narrower bubble avatar column, as in NativeTimelineMessageLayout.
        (re.compile(r"avatarWidth: MessageRowLayoutMetrics[.]avatarDiameter,"),
         "avatarWidth: avatarDiameter,"),
    ],
    # A phone shows no hover timestamps in the gutter, so a bubble keeps the avatar's own gap rather than the gutter's width.
    "NativeTimelineMessageLayout.swift": [
        (re.compile(r"let columnGap = MessageRowLayoutMetrics[.]columnGap[(]timestampGutterWidth: metrics[.]timestampGutterWidth[)]"),
         "let columnGap = usesBubbles ? MessageRowLayoutMetrics.avatarColumnGap : MessageRowLayoutMetrics.columnGap(timestampGutterWidth: metrics.timestampGutterWidth)"),
        # A phone's bubble avatar is smaller than the list's, so its column shrinks to fit it and the avatar
        # keeps the same margin from the screen's edge that an outgoing bubble keeps on the other side.
        (re.compile(r"private var avatarWidth: CGFloat [{] MessageRowLayoutMetrics[.]avatarDiameter [}]"),
         "private var avatarWidth: CGFloat { usesBubbles ? NativeTimelineBubbleLayout.avatarDiameter : MessageRowLayoutMetrics.avatarDiameter }"),
    ],
    "ChatWorkspaceView.swift": [
        # Columns fill the screen to the home indicator, which each column's content then clears itself.
        (re.compile(r"[.]ignoresSafeArea\([.]container, edges: [.]top\)\n(        [.]preference\(key: SupplementaryPaneFramePreferenceKey)"),
         lambda m: ".ignoresSafeArea(.container, edges: [.top, .bottom])\n" + m.group(1)),
        # The divider parts side-by-side columns; a phone's column covers the conversation and drew a line down the screen's edge.
        (re.compile(r"(\n( +)Divider\(\)\n +[.]ignoresSafeArea\([.]container, edges: [.]top\))"),
         lambda m: m.group(1) + f"\n{m.group(2)}    .opacity(0)"),
        # A phone's member list and search results cover the conversation, so they take the screen's width.
        (re.compile(r"[.]frame\(width: ChatChromeMetrics[.]memberListWidth\)"),
         ".frame(minWidth: 0, maxWidth: .infinity)"),
        # A phone's column covers the conversation with the theme itself, not a flat tint of it.
        (re.compile(r"content: AnyView\(columnContent\(column\)\)"),
         "content: AnyView(columnContent(column).background { SakuraCordThemeBackground().ignoresSafeArea() })"),
    ],
    # A touch menu ends at the point it is given; from a toolbar button's leading corner it hung off to the button's left.
    # A phone's typing bubble carries the typist's picture beside it, where an incoming bubble's avatar sits,
    # rather than a stack of avatars inside the bubble; in a DM too, so the bubble moves over to make room.
    # The Experimental page's Stacked Typing Avatars brings the stack back in group conversations.
    "TypingBubbleIndicator.swift": [
        (re.compile(r"(\n    let channel: Channel\n)"),
         lambda m: m.group(1) + "    @AppStorage(\"dev.sakuracord.typing.stacked-avatars\") private var stacksTypingAvatars = false\n"),
        (re.compile(r"(        let typists = showsAvatars)\n"),
         lambda m: m.group(1) + " && (UIDevice.current.userInterfaceIdiom != .phone || stacksTypingAvatars)\n"),
        (re.compile(r"(incomingBubbleMinX\(\n +showsAvatar: showsAvatars)(,)"), lambda m: m.group(1) + " || UIDevice.current.userInterfaceIdiom == .phone" + m.group(2)),
        (re.compile(r"(        [.]frame\(maxWidth: [.]infinity, alignment: [.]leading\)\n)(        [.]transaction [{] [$]0[.]animation = nil [}]\n)"),
         lambda m: m.group(1) + """        .overlay(alignment: .bottomLeading) {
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
""" + m.group(2)),
    ],
    "ThreadToolbarActions.swift": [
        # A native menu morphs out of its button; the AppKit pop-up menu appears at a point instead.
        (re.compile(r"(    var body: some View [{]\n)(        Button [{]\n            presenter[.]show\(ThreadActionsMenu[^\n]*\n)"),
         lambda m: m.group(1) + "        PadThreadActionsMenu(menu: ThreadActionsMenu(model: model, thread: thread, surface: surface)) { Label(\"More\", systemImage: \"ellipsis\") }\n    }\n\n    private var popUpBody: some View {\n" + m.group(2)),
        (re.compile(r"at: NSPoint\(x: 0, y: -4\), in: anchor"),
         "at: NSPoint(x: anchor.bounds.maxX, y: anchor.bounds.maxY + 4), in: anchor"),
    ],
    # A phone's timeline runs on under the composer to the screen's edge, rather than ending in a hard line above it.
    "MessageTimelineView.swift": [
        (re.compile(r"([.]scrollEdgeEffectStyle\([.]soft, for: [.]top\)\n +[.]ignoresSafeArea\([.]container, edges: )[.]top\)"),
         lambda m: m.group(1) + "UIDevice.current.userInterfaceIdiom == .phone ? [.top, .bottom] : .top)"),
        # The system edge blur reaches down past the toolbar; a phone's fades out a little above the Dynamic Island's middle,
        # at half the status bar's height less 10pt.
        (re.compile(r"[.]scrollEdgeEffectStyle\([.]soft, for: [.]top\)\n"),
         lambda m: m.group(0) + """        .scrollEdgeEffectHidden(UIDevice.current.userInterfaceIdiom == .phone, for: .top)
        .overlay(alignment: .top) {
            if UIDevice.current.userInterfaceIdiom == .phone {
                PadEdgeBlur(edge: .top)
                    .frame(height: max(0, PadSafeArea.top * 0.5 - 10))
                    .ignoresSafeArea(edges: .top)
            }
        }
"""),
    ],
    "WorkspaceColumnsHost.swift": [
        (re.compile(r"WorkspaceColumnsGeometry[.]shared"), "WorkspaceColumnsGeometry.forWindow(window)"),
        # Too narrow to share: columns slide over the conversation and hide it, opaque.
        (re.compile(r"max\(paneWidth, ChatChromeMetrics[.]sideConversationMinimumWidth\)"), "padPaneWidth"),
        (re.compile(r": max\(inspectorWidth, ChatChromeMetrics[.]memberListWidth\)"), ": padIsNarrow ? bounds.width : min(max(inspectorWidth, ChatChromeMetrics.memberListWidth), bounds.width)"),
        (re.compile(r"(    private func width\(of column: WorkspaceColumnsHost[.]Column\) -> CGFloat [{]\n)"),
         lambda m: """    private var padIsNarrow: Bool { PadLayout.isNarrow(bounds.width) }

    private var padPaneWidth: CGFloat {
        padIsNarrow ? bounds.width : max(paneWidth, ChatChromeMetrics.sideConversationMinimumWidth)
    }

""" + m.group(1)),
        (re.compile(r"[?] padPaneWidth(\n *: trailingCoverage)"), lambda m: "? (padIsNarrow ? 0 : padPaneWidth)" + m.group(1)),
        (re.compile(r"(private func trailingCoverage\(at time: CFTimeInterval, provisionalStart: CFTimeInterval[?]\) -> CGFloat [{]\n)"),
         lambda m: m.group(1) + "        if padIsNarrow { return 0 }\n"),
        (re.compile(r"covered = paneWidth\n"), "covered = padIsNarrow ? 0 : paneWidth\n"),
        (re.compile(r"island[.]column[.]isDeparting [?] covered : shown"), "island.column.isDeparting && !padIsNarrow ? covered : shown"),
        (re.compile(r"(( *)let shown = width [*] island[.]reveal[.]value\(at: time\)\n)"),
         lambda m: m.group(1) + m.group(2) + "island.view.backgroundColor = padIsNarrow && UIDevice.current.userInterfaceIdiom != .phone ? PadLayout.coverColor(isDark: traitCollection.userInterfaceStyle == .dark) : nil\n"),
        (re.compile(r"return AnyView\(content[.]environment\(\\[.]self, environment\)\)"), r"return AnyView(PadToolbarSafeArea(content: content.environment(\\.self, environment)))"),
        # UIHostingController's view is opaque by default; NSHostingController's is transparent.
        (re.compile(r"^( *)host[.]sizingOptions = \[\]$", re.M), lambda m: f"{m.group(0)}\n{m.group(1)}host.view.backgroundColor = .clear"),
        (re.compile(r"translatesAutoresizingMaskIntoConstraints = false"), "translatesAutoresizingMaskIntoConstraints = true"),
    ],
    "ConversationFooterHost.swift": [
        # UIHostingController's view is opaque by default; NSHostingController's is transparent.
        (re.compile(r"^( *)host[.]sizingOptions = \[\]$", re.M), lambda m: f"{m.group(0)}\n{m.group(1)}host.view.backgroundColor = .clear"),
        (re.compile(r"translatesAutoresizingMaskIntoConstraints = false"), "translatesAutoresizingMaskIntoConstraints = true"),
        # The footer's own padding already clears the screen edge, and the conversation around it already makes room for the
        # keyboard; the host would add either height again, and report a footer as tall as the keyboard.
        (re.compile(r"^( *)host[.]view[.]backgroundColor = [.]clear$", re.M), lambda m: f"{m.group(0)}\n{m.group(1)}host.safeAreaRegions = []"),
    ],
    # A rail row's drag would otherwise claim every touch that moves, leaving none to scroll.
    "ServerRailDragging.swift": [
        (re.compile(r"DragGesture\(minimumDistance: 6, coordinateSpace: [.]global\)\s*[.]onChanged [{] drag[.]changed\(id, [$]0\) [}]\s*[.]onEnded [{] drag[.]ended\(id, [$]0\) [}]"),
         "PadRailReorderGesture(changed: { drag.changed(id, $0) }, ended: { drag.ended(id, $0) })"),
        (re.compile(r"[.]simultaneousGesture\(\s*PadRailReorderGesture"), ".gesture(\n                PadRailReorderGesture"),
        (re.compile(r"_ value: DragGesture[.]Value"), "_ value: PadRailDragValue"),
    ],
    # A concentric shape takes its corners from the phone's screen, so the folder rounds far more than
    # the icons masked inside it, whose corners then poke out; fixed radii keep 17 around 13 inset by 4.
    "ServerFolderRailView.swift": [
        (re.compile(r"ConcentricRectangle\(cornerRadius: (InterfaceScale[.]metric\([^)]*\)(?: [*] \w+)?)"),
         lambda m: f"RoundedRectangle(cornerSize: CGSize(width: {m.group(1)}, height: {m.group(1)})"),
    ],
    "ServerRailView.swift": [
        # The rail's home tile is a control, so it is interactive Liquid Glass, tinted when selected.
        (re.compile(r"[.]background\(\n\s+home[.]isSelected\n\s+[?] SakuraCordAccentColor[.]color\n\s+: Color[.]secondary[.]opacity\(0[.]16\),\n\s+in: (ConcentricRectangle\(cornerRadius: InterfaceScale[.]metric\(13\), style: [.]continuous\))\n\s+[)]"),
         # A concentric shape gives the interactive glass a circular highlight inside the tile; a plain
         # rounded rectangle, like the Add Server tile's, keeps it to the tile's own edge.
         lambda m: ".glassEffect(home.isSelected ? .regular.tint(PadAccent.vivid.opacity(0.5)).interactive() : .regular.interactive(), in: .rect(cornerRadius: InterfaceScale.metric(13), style: .continuous))"),
        # The Favorites tile is a control like the home tile, so it gets the same interactive Liquid Glass.
        (re.compile(r"[.]background\(\n\s+isSelected [?] SakuraCordAccentColor[.]color : Color[.]secondary[.]opacity\(0[.]16\),\n\s+in: ConcentricRectangle\(cornerRadius: InterfaceScale[.]metric\(13\), style: [.]continuous\)\n\s+[)]"),
         lambda m: ".glassEffect(isSelected ? .regular.tint(PadAccent.vivid.opacity(0.5)).interactive() : .regular.interactive(), in: .rect(cornerRadius: InterfaceScale.metric(13), style: .continuous))"),
        # iPadOS draws the hard edge as a visible box over the window's corner, and a phone's soft edge
        # fades the topmost server icons out entirely while their badges stay drawn.
        (re.compile(r"[.]scrollEdgeEffectStyle\([.]hard, for: [.]top\)"),
         ".scrollEdgeEffectHidden(UIDevice.current.userInterfaceIdiom != .phone, for: .top)\n        .mask {\n            VStack(spacing: 0) {\n                if UIDevice.current.userInterfaceIdiom == .phone {\n                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: PadSafeArea.top)\n                }\n                Rectangle()\n            }\n            .ignoresSafeArea(.container, edges: .all)\n        }\n        // A scroll view clips at its own bounds, so on a phone it reaches up under the status bar,\n        // starting its icons below it; a soft edge and a fade take icons and their badges out beneath the clock.\n        // The drawer lays the rail out below the status bar, leaving it no inset to ignore there.\n        .contentMargins(.top, PadSafeArea.top, for: .scrollContent)\n        .padding(.top, -PadSafeArea.top)"),
        # A rounded capsule, not a full-width hairline, sets the DMs apart from the servers below.
        (re.compile(r"Divider\(\)[.]padding\([.]horizontal, InterfaceScale[.]metric\(12\)\)"),
         "Capsule().fill(.quaternary).frame(height: 2).padding(.horizontal, InterfaceScale.metric(18))"),
        (re.compile(r"[.]onScrollPhaseChange [{] _, phase in\n\s+if drag[.]isScrolling"), lambda m: ".scrollDisabled(drag.draggedID != nil)\n        " + m.group(0)),
        # The rail runs under the home indicator and the display's rounded corner, so its last tile (Add Server) was cut off by them.
        (re.compile(r"(            [.]padding[(][.]bottom, InterfaceScale[.]metric[(]12[)])([)]\n            [.]animation[(]reduceMotion [?] nil : ServerRailAnimations[.]folderExpansion)"),
         lambda m: m.group(1) + " + PadSafeArea.bottom" + m.group(2)),
    ],
    # UIKit draws text for a top-left origin, which this bitmap context doesn't have.
    "DiscordComponentControls.swift": [
        (re.compile(r"(NSGraphicsContext[.]current = context\n)( *)(NSColor[.]clear[.]setFill\(\)\s*NSRect\(\s*x: 0,\s*y: 0,\s*width: (atlasW|w)idth,\s*height: (atlasHeight|height))"),
         lambda m: f"{m.group(1)}{m.group(2)}context.cgContext.translateBy(x: 0, y: CGFloat({m.group(5)}))\n{m.group(2)}context.cgContext.scaleBy(x: 1, y: -1)\n{m.group(2)}{m.group(3)}"),
    ],
    # A text field's baseline sits apart from the symbol's on iPadOS.
    "PollCreationView.swift": [
        (re.compile(r'HStack\(alignment: [.]firstTextBaseline, spacing: InterfaceScale[.]metric\(11\)\) [{](\s*Image\(systemName: "chart[.]bar[.]xaxis"\))'),
         lambda m: "HStack(alignment: .center, spacing: InterfaceScale.metric(11)) {" + m.group(1)),
    ],
    # A touch can come to rest at the loaded edge without a gesture starting there,
    # which is the only intent macOS looks for, and newer pages then never load.
    "NativeMessageTimelineCoordinatorScrolling.swift": [
        # A resize that lands while a SwiftUI update is applying (the keyboard's, as the first typed character
        # updates the composer) was recorded and dropped, so the list was never pinned to the new bottom.
        (re.compile(r"            lastViewportSize = viewportSize\n            guard !isApplyingUpdate else [{] return true [}]\n"),
         lambda m: "            guard !isApplyingUpdate else {\n                Task { @MainActor [weak self] in _ = self?.reconcileViewportGeometryIfNeeded() }\n                return true\n            }\n            lastViewportSize = viewportSize\n"),
        # The canvas spans the whole document, so scrolling never jumps a window that repaints
        # every row at once; NSViewportBackingView draws only the tiles that come into reach.
        (re.compile(r"static let overscan: CGFloat = 320"), "static let overscan: CGFloat = 1_000_000"),
        (re.compile(r"(let hasIntent = switch direction [{]\s*case [.]earlier: hasEarlierHistoryScrollIntent\s*case [.]later: )hasLaterHistoryScrollIntent"),
         lambda m: m.group(1) + "initialPositionConversation == parent.conversation"),
        # A touch drag carries no mouse event, so read intent comes from the finger itself;
        # otherwise a held backlog is never released and the channel stays unread.
        (re.compile(r" *let eventType = scrollView[.]window[?][.]currentEvent[?][.]type [?][?] NSApp[.]currentEvent[?][.]type\n"), ""),
        (re.compile(r"guard eventType == [.]leftMouseDown [|][|] eventType == [.]leftMouseDragged,"),
         "guard scrollView.isTracking || scrollView.isDecelerating,"),
        # UIScrollView moves its own offset after a send (composer and inset changes), which
        # would end the send flight at once; a drag still ends it through live-scroll start.
        (re.compile(r"(canvas[?][.]dismissOffscreenReactionPopovers\(\)\n\s*)canvas[?][.]dismissHoverPresentationForScroll\(\)"),
         lambda m: m.group(1) + "if canvas?.sendTransitions.isEmpty != false { canvas?.dismissHoverPresentationForScroll() }"),
    ],
    # Being the key window is too narrow on iPadOS, where a visible app in Stage Manager
    # need not hold key status, and a watched stream would never receive video.
    "AppModelScreenSharing.swift": [
        (re.compile(r"let isEnabled = mainWindowIsActive && intent[.]isEnabled"), "let isEnabled = intent.isEnabled"),
    ],
    # The symbol supplies only its shape; a translucent palette color doesn't reach it reliably.
    "NativeTimelineRowPainterComponents.swift": [
        (re.compile(r"paletteColors:\s*\[resolvedColor\]"), "paletteColors: [resolvedColor.withAlphaComponent(1)]"),
        (re.compile(r"(from image: NSImage,\s*scale: CGFloat,\s*appearance: NSAppearance)(\s*\) -> NSImage[?])"), r"\g<1>,\n        resolvedColor: NSColor\g<2>"),
        (re.compile(r"(from: configuredImage,\s*scale: CGFloat\(scaleQuarter\) / 4,\s*appearance: appearance)(\s*\))"), r"\g<1>,\n            resolvedColor: resolvedColor\g<2>"),
        (re.compile(r"(hints: \[[.]interpolation: NSImageInterpolation[.]high\]\s*\)\n)( *)graphics[.]flushGraphics\(\)"), r"\g<1>\g<2>resolvedColor.setFill()\n\g<2>UIRectFillUsingBlendMode(CGRect(origin: .zero, size: size), .sourceIn)\n\g<2>graphics.flushGraphics()"),
        (re.compile(r"systemSymbol\(\s*SakuraCordSystemSymbol[.]emojiFaceGrinning,\s*in: NativeTimelineReactionAddControlGeometry[.]iconFrame\(in: frame\),\s*color: NSColor[.]labelColor[.]withAlphaComponent\(0[.]8\),\s*inset: 0,\s*weight: [.]medium\s*\)"),
         "PadCenteredSymbol.draw(SakuraCordSystemSymbol.emojiFaceGrinning, in: frame, visibleHeight: InterfaceScale.metric(15), color: NSColor.labelColor.withAlphaComponent(0.8))"),
    ],
    # iPadOS has no browser to look up; opening a web URL already goes to the default one.
    # A phone's width fits one column of compact cards; 16:9 cards left a few small tiles floating in padding.
    "VoiceChannelView.swift": [
        (re.compile(r"LazyVGrid\(columns: columns, spacing: InterfaceScale[.]metric\(12\)\) [{]"), "VStack(spacing: InterfaceScale.metric(12)) {"),
        (re.compile(r"[.]aspectRatio\(16 / 9, contentMode: [.]fit\)\n"), ".frame(height: InterfaceScale.metric(132))\n"),
    ],
    # The footer overlaid its Start Sharing button on the settings buttons, and their labels wrapped; on a phone they stack.
    "ScreenShareWindowOverlay.swift": [
        (re.compile(r"        ZStack [{]\n            HStack\(spacing: InterfaceScale[.]metric\(10\)\) [{]\n                settingsButton\("),
         "        VStack(spacing: InterfaceScale.metric(10)) {\n            HStack(spacing: InterfaceScale.metric(8)) {\n                settingsButton("),
        (re.compile(r"            HStack [{]\n                Spacer\(\)\n                primaryButton\n            [}]\n"), "            primaryButton\n"),
        (re.compile(r"( *)[.]font\([.]interface\([.]callout\)[.]weight\([.]medium\)\)\n"),
         lambda m: m.group(0) + m.group(1) + ".lineLimit(1)\n" + m.group(1) + ".minimumScaleFactor(0.8)\n"),
        (re.compile(r"[.]padding\([.]horizontal, InterfaceScale[.]metric\(14\)\)\n( +)[.]frame\(height: InterfaceScale[.]metric\(40\)\)"),
         lambda m: ".padding(.horizontal, InterfaceScale.metric(10))\n" + m.group(1) + ".frame(height: InterfaceScale.metric(40))"),
    ],
    # A tall phone left a 16:9 tile floating in a square frame with empty bands above and below; the tile fills its frame instead,
    # and one participant gets the whole area.
    "VoiceVideoGrid.swift": [
        (re.compile(r"(private struct VoiceParticipantTile: View [{].*?)[.]aspectRatio\(16 / 9, contentMode: [.]fit\)\n", re.S), r"\1"),
        (re.compile(r"(        guard !spans[.]isEmpty else [{] return VoiceGridLayout\(frames: \[\]\) [}]\n)"),
         lambda m: m.group(1) + "        if spans == [1] {\n            return VoiceGridLayout(frames: [CGRect(x: padding, y: padding, width: max(1, size.width - padding * 2), height: max(1, size.height - padding * 2))])\n        }\n"),
    ],
    "MediaViewerActions.swift": [
        # Photos takes images and videos from a temporary copy, beside the Files picker's folder save.
        (re.compile(r"import Foundation\n"), "import Foundation\nimport Photos\n"),
        (re.compile(r"nonisolated enum MediaSaveDestination: Sendable [{]\n    case saveAs\n"),
         "extension RichMediaItem {\n    var canSaveToPhotos: Bool {\n        switch kind {\n        case .image, .video: true\n        default: false\n        }\n    }\n}\n\nnonisolated enum MediaSaveDestination: Sendable {\n    case photos\n    case saveAs\n"),
        (re.compile(r"        case [.]defaultFolder:\n"),
         "        case .photos:\n            destination = FileManager.default.temporaryDirectory.appendingPathComponent(\n                \"\\(UUID().uuidString)-\" + MediaViewerFilePolicy.suggestedFilename(title: item.title, sourceURL: item.url, contentType: item.contentType)\n            )\n        case .defaultFolder:\n"),
        (re.compile(r"        if settings[.]revealsCompletedDownloads [{]\n"),
         "        if saveDestination == .photos {\n            defer { try? FileManager.default.removeItem(at: destination) }\n            let isVideo = item.kind == .video\n            try await PHPhotoLibrary.shared().performChanges {\n                if isVideo {\n                    _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: destination)\n                } else {\n                    _ = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: destination)\n                }\n            }\n            return destination\n        }\n        if settings.revealsCompletedDownloads {\n"),
        # runModal spins the main run loop, which hangs the app when the picker cannot present over the menu that opened it.
        (re.compile(r"        let response = panel[.]runModal[(][)]\n"), "        let response = await panel.begin()\n"),
        (re.compile(r"static func openInBrowser\(_ url: URL\) [{].*?\n    [}]\n", re.S),
         "static func openInBrowser(_ url: URL) {\n        NSWorkspace.shared.open(url)\n    }\n"),
    ],
    # A UIControl keeps its touches, so the press arrives as a control event, and the
    # point below the button is a positive y in UIKit's top-left coordinates.
    "MediaViewerMoreMenuButton.swift": [
        (re.compile(r"( *)button[.]action = #selector\(Coordinator[.]showMenu\(_:\)\)"),
         r"\g<0>\n\g<1>button.addTarget(context.coordinator, action: #selector(Coordinator.showMenu(_:)), for: .touchUpInside)"),
        (re.compile(r"makeMenu\(\)[.]popUp\(\s*positioning: nil,\s*at: NSPoint\(x: 0, y: -4\),\s*in: sender\s*\)"),
         "let anchor: NSView = sender.window?.contentView ?? sender\n            makeMenu().popUp(positioning: nil, at: sender.convert(NSPoint(x: 0, y: sender.bounds.maxY + 4), to: anchor), in: anchor)"),
        (re.compile(r"    override func mouseDown\(with event: NSEvent\) [{].*?\n    [}]\n\n    override func rightMouseDown\(with event: NSEvent\) [{] mouseDown\(with: event\) [}]\n", re.S), ""),
    ],
    "GeneralInputSettingsServices.swift": [
        (re.compile(r"var checksSpelling = false\n    var correctsSpellingAutomatically = false"),
         "var checksSpelling = true\n    var correctsSpellingAutomatically = true"),
    ],
    "ComposerTextView.swift": [
        # Writing Tools stays off on the Mac composer; on the phone it is part of the keyboard's suggestions.
        (re.compile(r"textView[.]writingToolsBehavior = [.]none"), "textView.writingToolsBehavior = .complete"),
        # The SwiftUI selection can lag a move behind the caret; applying it while the draft is unchanged and focused
        # snapped the caret back to the previous line. It still applies after an edit made elsewhere (mention, emoji, translation).
        (re.compile(r"(        if )(ComposerEmojiAttributedText[.]serialize[(]textView[.]attributedString[(][)][)] != text\n)"),
         lambda m: "        let isEditingInPlace = textView.isFirstResponder && ComposerEmojiAttributedText.serialize(textView.attributedString()) == text\n" + m.group(1) + m.group(2)),
        (re.compile(r"(            if textView[.]selectedRange[(][)] != displayed) [{]\n"),
         lambda m: m.group(1) + ", !isEditingInPlace {\n"),
        # A draft restored into the view never passes through textDidChange, so its height would stay at one line.
        (re.compile(r"( *)textView[.]textStorage[?][.]setAttributedString\(replacement\)\n"),
         lambda m: m.group(0) + f"{m.group(1)}textView.invalidateIntrinsicContentSize()\n{m.group(1)}textView.enclosingScrollView?.invalidateIntrinsicContentSize()\n"),
        # The software keyboard rises only when the reader taps the composer, not on every channel change.
        (re.compile(r"(            if parent[.]isFocused) [{]\n(                Task [{] @MainActor \[weak textView\] in)"),
         lambda m: m.group(1) + ", UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(2)),
        (re.compile(r"(( *)let textView = ComposerNSTextView\(frame: [.]zero, textContainer: textContainer\)\n)"),
         lambda m: m.group(1) + m.group(2) + "textView.textDropDelegate = PadComposerDrops.refusing\n"),
        # UIKit returns focus to the composer when a menu closes, even with a modal open over it.
        (re.compile(r"(final class ComposerNSTextView: ComposerFocusReportingTextView [{]\n)"),
         r"\g<1>    override var canBecomeFirstResponder: Bool {\n        WindowModalCoordinator.allowsInput(for: self) && super.canBecomeFirstResponder\n    }\n\n    private let padAnimatedEmoji = PadAnimatedEmojiOverlay()\n\n    override func layoutSubviews() {\n        super.layoutSubviews()\n        padAnimatedEmoji.sync(in: self)\n    }\n\n"),
        (re.compile(r"layoutManager[.]usedRect\(for: textContainer\)[.]maxY"), "textView.ak_fittingTextHeight(width: proposedWidth)"),
        (re.compile(r"guard let textView = responder as[?] NSTextView else [{] return false [}]"),
         "guard let textView = responder as? NSTextView else { return responder is UITextField }"),
        (re.compile(r"private func readAttachments\(from pasteboard: NSPasteboard\) -> Bool [{].*?\n    [}]\n", re.S),
         """private func readAttachments(from _: NSPasteboard) -> Bool {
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
"""),
    ],
    "InterfaceScale.swift": [
        # Read at arm's length on a tablet: 100% in Settings is a little larger than on macOS.
        (re.compile(r"(registrar[.]access\(self, keyPath: \\[.]factor\)\n( *))return storage[.]withLock [{] [$]0 [}]"),
         lambda m: m.group(1) + "return (storage.withLock { $0 } * 1.1 * 100).rounded() / 100"),
        (re.compile(r"let isDefault = InterfaceScale[.]factor == 1 [|][|] isNested"), "let isDefault = isNested"),
        (re.compile(r"if !isDefault [{] size = InterfaceScale[.]controlSize\(size\) [}]"), "if !isDefault { size = InterfaceScale.controlSize(size == .regular ? .small : size) }"),
        (re.compile(r"guard InterfaceScale[.]factor != 1 else [{]\s*return [.]system\(style, design: design, weight: weight\)\s*[}]\s*"), ""),
    ],
    "ChatChromeMetrics.swift": [
        (re.compile(r"static let toolbarIconButtonWidth: CGFloat = 37"), "static let toolbarIconButtonWidth: CGFloat = 44"),
        # A phone is narrower than the macOS picker, which would otherwise be clipped on both sides.
        (re.compile(r"static var emojiPickerWidth: CGFloat [{] InterfaceScale[.]metric\(520\) [}]"),
         "static var emojiPickerWidth: CGFloat { min(InterfaceScale.metric(520), UIScreen.appBounds.width - 24) }"),
        (re.compile(r"static let sidebarTitleCenterY: CGFloat = 25"), "static var sidebarTitleCenterY: CGFloat { UIWindow.ak_toolbarCenterY }"),
    ],
    "SakuraCordSignInExperience.swift": [
        # The form follows Continue quickly instead of after a long fade.
        (re.compile(r"[.]smooth\(duration: 0[.]9\)"), ".smooth(duration: 0.4)"),
        # Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        (re.compile(r"SakuraCordThemeStore[.]shared[.]activeTheme"), "SakuraCordGradientTheme.defaultTheme"),
        # A floating control bar: Liquid Glass, with room for a phone's touch targets.
        (re.compile(r"(Label\(\"Offline preview\", systemImage: \"network[.]slash\"\)\n\s+[.]foregroundStyle\([.]secondary\))"),
         lambda m: m.group(1) + "\n                .labelStyle(.iconOnly)"),
        (re.compile(r"HStack\(spacing: InterfaceScale[.]metric\(12\)\) [{](\n\s+Label\(\"Offline preview)"), lambda m: "HStack(spacing: InterfaceScale.metric(18)) {" + m.group(1)),
        (re.compile(r"[.]font\([.]interface\([.]caption\)\)\n(\s+)[.]controlSize\([.]small\)\n\s+[.]padding\([.]horizontal, InterfaceScale[.]metric\(14\)\)\n\s+[.]padding\([.]vertical, InterfaceScale[.]metric\(8\)\)\n\s+[.]background\([.]regularMaterial, in: Capsule\(\)\)"),
         lambda m: ".font(.interface(.subheadline))\n" + m.group(1) + ".padding(.horizontal, InterfaceScale.metric(20))\n" + m.group(1) + ".padding(.vertical, InterfaceScale.metric(12))\n" + m.group(1) + ".glassEffect(.regular.interactive(), in: Capsule())"),
        (re.compile(r"Rectangle\(\)\s*[.]fill\(colorScheme == [.]dark [?] Color\(hex: 0x101018\) : Color\(hex: 0xF6F5FA\)\)\s*[.]colorEffect\(ShaderLibrary[.]bundle\([.]module\)[.]sakuraSignInLight\(.*?\)\)\n", re.S),
         """MetalShaderSurface(
                function: "sakuraSignInLight",
                elapsed: elapsed,
                colors: [colors[0], colors[colors.count / 2], colors[colors.count - 1]],
                scalar: colorScheme == .dark ? 1 : 0,
                base: colorScheme == .dark ? Color(hex: 0x101018) : Color(hex: 0xF6F5FA)
            )
"""),
    ],
    "SakuraCordAuthenticationComponents.swift": [
        # Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        (re.compile(r"SakuraCordThemeStore[.]shared[.]activeTheme"), "SakuraCordGradientTheme.defaultTheme"),
        # The card is Liquid Glass tinted by the theme, rather than a frosted material under a painted gradient.
        (re.compile(r"\n        let cardColors = .*?\n        [}]\n", re.S), "\n"),
        (re.compile(r"[.]background\(\s*[.]regularMaterial,.*?[.]shadow\([^\n]*\n", re.S),
         ".glassEffect(.regular.tint(firstColor.opacity(0.14)), in: .rect(cornerRadius: SakuraCordAuthenticationMetrics.cardRadius))\n            .containerShape(.rect(cornerRadius: SakuraCordAuthenticationMetrics.cardRadius))\n"),
        # A phone-width card cannot spare the macOS inset on each side.
        (re.compile(r"static var cardInset: CGFloat [{] InterfaceScale[.]metric\(36\) [}]"),
         "static var cardInset: CGFloat { InterfaceScale.metric(20) }"),
        (re.compile(r"Rectangle\(\)\s*[.]fill\([.]white\)\s*[.]colorEffect\(ShaderLibrary[.]bundle\([.]module\)[.]sakuraAuthenticationLoading\(.*?\)\)\n", re.S),
         """MetalShaderSurface(
                            function: "sakuraAuthenticationLoading",
                            elapsed: elapsed,
                            colors: [colors[0], colors[colors.count - 1]],
                            scalar: intensity
                        )
"""),
    ],
    "SakuraCordWelcomePetalAtlas.swift": [
        # Sized for a wide window; on a phone the wordmark can fill most of the width.
        (re.compile(r"min\(fontSize, width [*] 0[.]112\)"), "min(fontSize, width * 0.18)"),
    ],
    "GradientThemeEditor.swift": [
        # The ring and both dials sit in one row, which at macOS sizes is wider than a phone. A phone's width
        # does not grow with the interface size, so there the row keeps fixed points rather than crowding at larger sizes.
        (re.compile(r"static var (diameter|sideControlDiameter|brightnessTickRadius|brightnessIndicatorWidth|brightnessIndicatorHeight|intensityTrackHeight): CGFloat [{] InterfaceScale[.]metric\((\d+)\) [}]"),
         lambda m: f"static var {m.group(1)}: CGFloat {{ {dict(diameter=180, sideControlDiameter=56, brightnessTickRadius=22, brightnessIndicatorWidth=16, brightnessIndicatorHeight=8, intensityTrackHeight=100)[m.group(1)]} }}"),
        # The title and its buttons do not fit one phone-width row, so the buttons go below it.
        (re.compile(r"HStack\(alignment: [.]center\) [{](\n\s+VStack\(alignment: [.]leading, spacing: InterfaceScale[.]metric\(3\)\))"),
         lambda m: "(UIDevice.current.userInterfaceIdiom == .phone ? AnyLayout(VStackLayout(alignment: .leading, spacing: InterfaceScale.metric(12))) : AnyLayout(HStackLayout(alignment: .center))) {" + m.group(1)),
        (re.compile(r"Spacer\(minLength: InterfaceScale[.]metric\(16\)\)(\n\s+HStack\(spacing: InterfaceScale[.]metric\(8\)\) [{]\n\s+ThemeRandomizeButton)"),
         lambda m: "if UIDevice.current.userInterfaceIdiom != .phone { Spacer(minLength: InterfaceScale.metric(16)) }" + m.group(1)),
    ],
    "MemberProfilePopover.swift": [
        # The sheet's pull-to-close reads only its own scroll position, so the card takes the profile's full height
        # and the sheet does all the scrolling; a capped inner scroll closed the card from mid-profile.
        (re.compile(r"height: min\(\n\s+(contentHeight [+] surfaceInset \* 2),\n\s+maximumPopoverHeight\n\s+\)"), r"height: \1"),
        (re.compile(r"([.]scrollIndicators\(editorModal == nil [^\n]+\n)"), lambda m: m.group(1) + "        .scrollBounceBehavior(.basedOnSize)\n"),
        # An inset surface over the theme read as a second card behind the profile, so on a phone it fills the card.
        (re.compile(r"(    private var surfaceInset: CGFloat [{]\n)        switch layout [{]\n.*?\n        [}]\n", re.S), lambda m: m.group(1) + "        0\n"),
        # The banner image is a UIKit layer that trails the sliding card by a frame, so the gradient under it
        # flashed several colours at its edges; with an image, one flat accent tone sits behind it instead.
        (re.compile(r"(                if )(usesSolidAccent)(, let accentHex [{]\n                    Color[(]hex: accentHex[)])"),
         lambda m: m.group(1) + "(usesSolidAccent || url != nil)" + m.group(3)),
        # The card is already the whole profile on a phone; the corner button only reopened it behind the sheet.
        (re.compile(r"(    private var profileExpansionButton: some View [{]\n        if openProfile != nil)"), lambda m: m.group(1) + ", UIDevice.current.userInterfaceIdiom != .phone"),
        # Controls floating over the banner are Liquid Glass.
        (re.compile(r"[.]background\([.]regularMaterial, in: (Circle|Capsule)\(\)\)"), lambda m: f".glassEffect(.regular, in: {m.group(1)}())"),
        # A phone's profile card spans the screen, its theme reaching the card's edges and following its corners.
        (re.compile(r"(    private var width: CGFloat [{]\n        )Self[.]preferredWidth"),
         lambda m: m.group(1) + "layout == .popover ? UIScreen.appBounds.width : Self.preferredWidth"),
        # Its theme reaches the screen's bottom edge, so it clears the home indicator itself.
        (re.compile(r"(            [.]frame\(minHeight: layout == [.]popover [?] InterfaceScale[.]metric\(236\) : 0, alignment: [.]top\)\n            [.]padding\([.]bottom, bottomPadding)\)"),
         lambda m: m.group(1).replace("bottomPadding", "(layout == .popover ? max(bottomPadding, PadSafeArea.bottom) : bottomPadding)") + ")"),
        (re.compile(r"(        guard layout == [.]expanded else [{] return )ConcentricRectangle\(cornerRadius: innerCornerRadius\)( [}])"),
         lambda m: m.group(1) + "layout == .popover ? ConcentricRectangle(corners: .concentric(minimum: .fixed(innerCornerRadius)), isUniform: false) : ConcentricRectangle(cornerRadius: innerCornerRadius)" + m.group(2)),
        # The editor's card spans the sheet on a phone, so its content takes the card's width, not the popover's 330, and the preview/editor divider has nothing beside it.
        (re.compile(r"(            if layout == [.]expanded)( [{]\n                Rectangle\(\)[.]fill\([.]separator\)[.]frame\(width: 1\))"),
         lambda m: m.group(1) + " && UIDevice.current.userInterfaceIdiom != .phone" + m.group(2)),
        (re.compile(r"if editor != nil [{]\n( +)profileScrollContent\(width: width - surfaceInset \* 2\)"),
         lambda m: "if editor != nil && UIDevice.current.userInterfaceIdiom != .phone {\n" + m.group(1) + "profileScrollContent(width: width - surfaceInset * 2)"),
        (re.compile(r"profileContent[.]frame\(width: width, height: contentHeight [+] surfaceInset \* 2, alignment: [.]top\)"),
         "profileContent.frame(height: contentHeight + surfaceInset * 2, alignment: .top)"),
        # Your own card edits your status in place, with an Add Status bubble when there is none.
        (re.compile(r"if editor != nil [|][|] member[.]customStatus[?][.]isEmpty == false [{]"),
         "if editor != nil || member.customStatus?.isEmpty == false || UIDevice.current.userInterfaceIdiom == .phone {"),
        (re.compile(r"                        ProfileStatusBubble\(\n                            text: member[.]customStatus [?][?] \"\",\n"
                    r"                            surfaceColor: avatarCutoutColor, width: statusBubbleWidth,\n"
                    r"                            isExpandedProfile: isExpandedProfile\n                        \)\n"),
         "                        PadOwnStatusControl(member: member, surfaceColor: avatarCutoutColor, width: statusBubbleWidth, isExpandedProfile: isExpandedProfile)\n"),
        # Your own card shows the song this phone is sharing.
        (re.compile(r"Array\(member[.]activities[.]enumerated\(\)\)"),
         "Array((isCurrentUser ? AppleMusicPresence.shared.addingSharedSong(to: member.activities) : member.activities).enumerated())"),
    ],
    # A phone stacks the tiles under their label, where a leading-pinned pair left the card's right side empty.
    "MessageAppearancePicker.swift": [
        (re.compile(r"(        [.]fixedSize\(\)\n)(    [}]\n[}]\n\nprivate struct MessageAppearanceCard)"),
         lambda m: m.group(1) + "        .frame(maxWidth: .infinity)\n" + m.group(2)),
    ],
    "ComposerCharacterCounter.swift": [
        (re.compile(r"[.]background\([.]regularMaterial, in: Capsule\(\)\)"), ".glassEffect(.regular, in: Capsule())"),
    ],
    "AddServerRailButton.swift": [
        (re.compile(r"[.]background\([.]quaternary, in: RoundedRectangle\(cornerRadius: InterfaceScale[.]metric\(13\)\)\)"),
         ".glassEffect(.regular.interactive(), in: .rect(cornerRadius: InterfaceScale.metric(13)))"),
    ],
    # A phone's status editor opens as a sheet that grows out of the bubble, as UIKit does for a glass button, not a popover floating above it.
    "ProfileCustomStatusEditor.swift": [
        (re.compile(r"(    @State private var isPresented = false\n    @State private var isHovered = false\n)"), lambda m: m.group(1) + "    @Namespace private var statusMorph\n"),
        (re.compile(r"StableAnchoredPopoverPresenter\(isPresented: isPresented, configuration: [.]toolbarPanel, onDismiss: [{] isPresented = false [}], content: [{]\n( +)ProfileCustomStatusEditor"),
         lambda m: "StableAnchoredPopoverPresenter(isPresented: isPresented && UIDevice.current.userInterfaceIdiom != .phone, configuration: .toolbarPanel, onDismiss: { isPresented = false }, content: {\n" + m.group(1) + "ProfileCustomStatusEditor"),
        (re.compile(r"(        [.]accessibilityLabel\(profile[.]customStatus == nil [?] \"Add custom status\" : \"Edit custom status\"\)\n)"),
         lambda m: m.group(1) + "        .matchedTransitionSource(id: \"status\", in: statusMorph)\n"
                   "        .sheet(isPresented: UIDevice.current.userInterfaceIdiom == .phone ? $isPresented : .constant(false)) {\n"
                   "            ProfileCustomStatusEditor(editor: editor, profile: profile)\n"
                   "                .environment(\\.colorScheme, colorScheme)\n"
                   "                .environment(\\.locale, locale)\n"
                   "                .navigationTransition(.zoom(sourceID: \"status\", in: statusMorph))\n"
                   "                .presentationDetents([.height(190)])\n"
                   "        }\n"),
        (re.compile(r"(    @FocusState private var isTextFocused: Bool\n)"), lambda m: m.group(1) + "    @Environment(\\.dismiss) private var dismissSheet\n"),
        (re.compile(r"popover[?][.]dismiss[?]\(\)"), "if let dismiss = popover?.dismiss { dismiss() } else { dismissSheet() }"),
        (re.compile(r"(        [.]onDisappear [{] popover[?][.]escapeAction = nil [}]\n)"), lambda m: m.group(1) + "        .task { if UIDevice.current.userInterfaceIdiom == .phone { isTextFocused = true } }\n"),
    ],
    "ProfileDisplayName.swift": [
        # The name is laid out bottom-up for an unflipped AppKit view, but a UIKit context is top-down.
        (re.compile(r"(        guard let context = NSGraphicsContext[.]current[?][.]cgContext, let naturalLayout else [{] return [}]\n)"),
         lambda m: m.group(1) + "        context.translateBy(x: 0, y: bounds.height)\n        context.scaleBy(x: 1, y: -1)\n"),
    ],
    "InterfaceSettingsPage.swift": [
        (re.compile(r"            Toggle\(\"Reply shadow\", isOn: \$value[.]replyShadow\)\n[^\n]*\n[^\n]*[.]settingsControlAnchor\([.]replyShadow, state: state\)\n"), ""),
        # Bubble layouts take a shape: SakuraCord's own, the classic iMessage tail, or iOS 26's.
        (re.compile(r"(                [.]settingsControlAnchor\([.]outgoingBubbleColor, state: state\)\n)"),
         lambda m: m.group(1) + "\n            PadBubbleStylePicker()\n"),
        (re.compile(r"(        SettingsPageForm\(page: [.]interface, state: state\) [{]\n)"), lambda m: m.group(1) + "            PadAppearanceSections()\n"),
    ],
    "DiscordLoginView.swift": [
        # The keyboard opens only when a field is tapped.
        (re.compile(r"focusedField = [.]identifier\n"), "\n"),
        (re.compile(r"focusedField = identifier[.]isEmpty \? [.]identifier : [.]password"), "focusedField = nil"),
        (re.compile(r"(        [.]task\(id: onboardingStep == nil\) [{])"), # A page that fits stays put; one that overflows, like a sign-in error with the QR code, still scrolls.
         lambda m: "        .scrollBounceBehavior(.basedOnSize)\n" + m.group(1)),
        # Sign-in is always dark; only the theme step follows the chosen appearance.
        (re.compile(r"(        [.]task\(id: onboardingStep == nil\) [{])"),
         lambda m: "        .preferredColorScheme(onboardingStep == .theme ? nil : .dark)\n" + m.group(1)),
        # The petals fill the screen, not just the area inside its safe insets, where they would end at a visible line.
        (re.compile(r"[.]frame\(width: geometry[.]size[.]width, height: geometry[.]size[.]height\)\n"),
         ".frame(width: geometry.size.width, height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom)\n"),
        # Every phone launch shows the intro's Continue; the theme step follows only until it has been set up.
        (re.compile(r"            case [.]welcome:\n                self[.]onboardingStep = [.]theme\n"),
         "            case .welcome:\n                // The phone's welcome goes straight in; theme setup lives in Settings.\n                onOnboardingCompleted()\n                self.onboardingStep = nil\n"),
        # Signing in is always SakuraCord pink, whatever theme a signed-in session chose.
        (re.compile(r"SakuraCordThemeStore[.]shared[.]activeTheme"), "SakuraCordGradientTheme.defaultTheme"),
        # The offline preview bar floats over the bottom of the scroll view; the card scrolls clear of it.
        (re.compile(r"([.]padding\([.]vertical, InterfaceScale[.]metric\(42\)\)\n)"),
         lambda m: m.group(1) + "                    .padding(.bottom, offlineService == nil ? 0 : InterfaceScale.metric(56))\n"),
        # Importing reads the Discord desktop app's local storage, which an iPhone does not have.
        (re.compile(r"\n +if onboardingStep == nil, challenge == nil, accountImportState == nil,\n +networkingEnabled, offlineService == nil [{]\n +Button\(\"Import account from Discord\"[^\n]*\n(?: +[^\n]*\n){6} +[}]\n"), "\n"),
        # The macOS window minimum is wider than a phone and pushed every card and the wordmark off screen.
        (re.compile(r"\n        [.]frame\(minWidth: InterfaceScale[.]metric\(860\), minHeight: InterfaceScale[.]metric\(600\)\)"), ""),
        (re.compile(r"[.]padding\([.]horizontal, InterfaceScale[.]metric\(34\)\)"), ".padding(.horizontal, InterfaceScale.metric(16))"),
        # A phone cannot scan its own screen, so the QR panel only made the card taller than the display.
        (re.compile(r"\n\n +Rectangle\(\)\n +[.]fill\(Color\(nsColor: [.]separatorColor\)[.]opacity\(0[.]72\)\)\n +[.]frame\(width: 1, height: InterfaceScale[.]metric\(300\)\)\n\n +DiscordRemoteAuthPanel\(\n +state: remoteAuthState,\n +retry: restartRemoteAuth\n +\)\n +[.]frame\(width: InterfaceScale[.]metric\(236\)\)"), ""),
        # The sign-in form and its QR code stack instead of sitting side by side.
        (re.compile(r"HStack\(alignment: [.]center, spacing: InterfaceScale[.]metric\(32\)\) [{](\n\s+VStack\(alignment: [.]leading, spacing: InterfaceScale[.]metric\(22\)\) [{]\n\s+DiscordLoginHeader)"),
         lambda m: "VStack(spacing: InterfaceScale.metric(24)) {" + m.group(1)),
        (re.compile(r"[.]frame\(width: InterfaceScale[.]metric\(390\), alignment: [.]leading\)"), ".frame(maxWidth: .infinity, alignment: .leading)"),
        (re.compile(r"[.]frame\(width: 1, height: InterfaceScale[.]metric\(300\)\)"), ".frame(height: 1)"),
    ],
    "SakuraCordWelcomeMetalView.swift": [
        (re.compile(r"try device[.]makeDefaultLibrary\(bundle: [.]module\)"), "try device.makeLibrary(source: SakuraMetalSources.welcomePetals, options: nil)"),
    ],
    "SettingsSidebar.swift": [
        # The empty state sits on the same translucent card as the other rows, not the list's blank white one.
        (re.compile(r"( +[.]foregroundStyle\([.]secondary\)\n)( +\} else \{\n +ForEach\(state[.]searchResults\))"),
         lambda m: m.group(1) + m.group(1).replace(".foregroundStyle(.secondary)", ".padSettingsRow()") + m.group(2)),
        (re.compile(r"ForEach\(SettingsSidebarGroupID[.]allCases.*?(?=\n                [}] else [{])", re.S),
         lambda m: """ForEach(PadSettingsLayout.sections(of: state.catalog), id: \\.first?.id) { pages in
                        Section {
                            ForEach(pages) { page in
                                SettingsSidebarPageRow(page: page, isSelected: state.selectedPage == page.id)
                            }
                        }
                    }"""),
        # A phone row is a white glyph on a tinted rounded square with a disclosure chevron, like a system Settings row.
        (re.compile(r"([.]labelStyle\(SettingsSidebarLabelStyle\(isSelected: isSelected\)\))"), lambda m: m.group(1) + "\n            .tint(page.id.padSettingsTint)"),
        (re.compile(r"            configuration[.]icon\n                [.]symbolVariant\([.]fill\)\n                [.]foregroundStyle\(\n                    isSelected [?] Color[.]primary : SakuraCordAccentColor[.]color\n                \)\n                [.]frame\(width: InterfaceScale[.]metric\(16\)\)\n            configuration[.]title\n"),
         """            if UIDevice.current.userInterfaceIdiom == .phone {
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
"""),
        # The account card is the page's main entry, so it is larger than the rows below it.
        (re.compile(r"size: InterfaceScale[.]metric\(28\),\n( +)// Reuse the current profile"),
         lambda m: "size: InterfaceScale.metric(56),\n" + m.group(1) + "// Reuse the current profile"),
        (re.compile(r'(Text\(account[.]resolvedDisplayName\)\n +[.]font\()[.]interface\([.]headline\)'), lambda m: m.group(1) + ".interface(.title3)"),
        (re.compile(r'(Text\("Manage Account", bundle: #bundle\)\n +[.]font\()[.]interface\([.]caption\)'), lambda m: m.group(1) + ".interface(.subheadline)"),
        # The account card opens a page too, so it carries the same chevron.
        (re.compile(r"(            [.]lineLimit\(1\)\n)(        [}]\n        [.]padding[(][.]vertical)"),
         lambda m: m.group(1) + "            Spacer(minLength: 0)\n            Image(systemName: \"chevron.right\").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)\n" + m.group(2)),
        (re.compile(r"[.]padding[(][.]vertical, InterfaceScale[.]metric\(2\)[)]\n( +[.]accessibilityElement\(children: [.]combine\)\n +\}\n\}\n\nprivate struct SettingsSidebarLabelStyle)"),
         lambda m: ".padding(.vertical, InterfaceScale.metric(10))\n" + m.group(1)),
        (re.compile(r"(\n +[.]tag\((?:SettingsPageID[.]myAccount|page[.]id)\))"), lambda m: m.group(1) + ".padSettingsRow()"),
        # A preselected page would open its detail and hide the page list on a phone, so none is selected until one is tapped.
        (re.compile(r"List\(selection: [$]selection\) [{]"),
         "List(selection: Binding<SettingsPageID?>(get: { hasChosen ? selection : nil }, set: { hasChosen = $0 != nil || UIDevice.current.userInterfaceIdiom != .phone; if let value = $0 { selection = value } })) {"),
        # A search result opens its page too; without this the page list stays up, since only a tapped row counted as a choice.
        (re.compile(r"onResultActivated: onSearchResultActivated"),
         "onResultActivated: { hasChosen = true; onSearchResultActivated() }"),
        # Popping back leaves the old row selected, which would swallow a second tap on it.
        (re.compile(r"            [.]listStyle[(][.]sidebar[)]\n"),
         "            .onAppear { hasChosen = false }\n            .padSettingsSidebarChrome()\n"),
        (re.compile(r"(    @State private var selection: SettingsPageID = [.]myAccount\n)"),
         lambda m: m.group(1) + "    @State private var hasChosen = UIDevice.current.userInterfaceIdiom != .phone\n"),
    ],
    "ProfileRichTextView.swift": [
        (re.compile(r"(?<![\w.])tracking\b|(?<=self[.])tracking\b"), "ownTrackingArea"),
    ],
    "NativeTimelineSendTransition.swift": [
        (re.compile(r"((?:[lL]ayer|Canvas[.]layer)[?]?[.]contents = )(?!nil)([^\n]+)"), lambda m: f"{m.group(1)}nsLayerContents({m.group(2)})"),
        # The overlay's layers are top-down on iOS, so the bubble's bottom is maxY, not minY, and the tail path
        # needs no flip. Without this the tail flew in at the bubble's top and jumped down when the row took over (#144).
        (re.compile(r"tailLayer[.]position = CGPoint[(]x: target[.]maxX, y: target[.]minY[)]"), "tailLayer.position = CGPoint(x: target.maxX, y: target.maxY)"),
        (re.compile(r"offset: CGPoint[(]x: field[.]maxX - target[.]maxX, y: field[.]minY - target[.]minY[)]"), "offset: CGPoint(x: field.maxX - target.maxX, y: field.maxY - target.maxY)"),
        (re.compile(r"\n *path[.]transform[(]using: AffineTransform[(]scaleByX: 1, byY: -1[)][)]\n"), "\n"),
        (re.compile(r"let root = CALayer\(\)"), "let root = layer"),
        (re.compile(r"^\s*layer = root\n", re.M), ""),
        # Glass reply bubbles sit beneath the canvas, so its glide does not carry them.
        (re.compile(r"^( +)layer[.]add[(]animation, forKey: transcriptGlide[.]key[)]\n", re.M),
         lambda m: m.group(0) + m.group(1) + "glideReplyGlass(animation, forKey: transcriptGlide.key)\n"),
        (re.compile(r"^( +)layer[?]?[.]removeAnimation[(]forKey: glide[.]key[)]\n", re.M),
         lambda m: m.group(0) + m.group(1) + "PadReplyGlass.layer(for: self).removeAnimation(forKey: glide.key)\n"),
    ],
    "NativeTimelineReactionTransition.swift": [
        (re.compile(r"^\s*layer = CALayer\(\)\n", re.M), ""),
    ],
    "NativeTimelineTextSpoilerGeometry.swift": [
        (re.compile(r"= view[.](textStorage|layoutManager|textContainer)(?=[, ])"), lambda m: f"= Optional(view.{m.group(1)})"),
    ],
    "SelectableMessageTextView.swift": [
        (re.compile(r"[$]0[.]rangeValue"), "$0"),
        (re.compile(r"textContainer[?][.](maximumNumberOfLines|lineBreakMode)"), lambda m: f"textContainer__KEEP?.{m.group(1)}"),
    ],
    "PickerSearchHeader.swift": [
        # A phone's search field is a glass capsule, as in the keyboard's own controls.
        (re.compile(r"(        [.]contentShape[(]Rectangle[(][)][)]\n)"),
         lambda m: "        .glassEffect(.regular, in: .capsule)\n        .padding(.horizontal, 12)\n        .padding(.vertical, 6)\n" + m.group(1)),
    ],
    "EmojiPickerView.swift": [
        # On a phone the picker fills its bottom sheet instead of sitting in a fixed-size popover.
        (re.compile(r"[.]frame\(width: ChatChromeMetrics[.]emojiPickerWidth, height: InterfaceScale[.]metric\(420\)\)"),
         ".frame(maxWidth: .infinity, maxHeight: .infinity)"),
        # Nine cells of this size overflow a phone-width picker, so the grid takes as many as fit.
        (re.compile(r"static let columns = 9"),
         "static var columns: Int { min(9, Int((ChatChromeMetrics.emojiPickerWidth - 72) / 46)) }"),
        # A phone's keyboard waits for a tap on the search field rather than covering the emoji on open.
        (re.compile(r"(\n {20})searchIsFocused = true(\n {20}await Task[.]yield\(\)\n {20}await model[.]loadDiscordEmojiSettings)"),
         lambda m: m.group(2)),
        (re.compile(r"(proxy[.]scrollTo\(EmojiDocumentRow[.]headerID\(for: firstSection\), anchor: [.]top\)\n {20}[}]\n {20}await Task[.]yield\(\)\n {20})searchIsFocused = true"),
         lambda m: m.group(1).rstrip()),
        (re.compile(r"(            return\n        [}]\n        guard !didAutofocus)( else [{] return [}]\n        requestFirstResponderWhenReady)"),
         lambda m: m.group(1) + ", UIDevice.current.userInterfaceIdiom != .phone" + m.group(2)),
        (re.compile(r"(        [.]task [{]\n            await Task[.]yield\(\)\n            )isFocused = true"),
         lambda m: m.group(1).rstrip()),
        (re.compile(r"(focusRequestIsScheduled = true\s*)Task [{] @MainActor \[weak self\] in"), lambda m: f"{m.group(1)}Task<Void, Never> {{ @MainActor [weak self] in"),
    ],
    "GIFPickerNativeGrid.swift": [
        (re.compile(r"max\(contentSize[.](width|height), layoutSize"), lambda m: f"max(nsContentSize.{m.group(1)}, layoutSize"),
        (re.compile(r"((?:[lL]ayer|Canvas[.]layer)[?]?[.]contents = )(?!nil)([^\n]+)"), lambda m: f"{m.group(1)}nsLayerContents({m.group(2)})"),
    ],
    "AnimatedRemoteImage.swift": [
        # With Metal acceleration on, every animation plays from the frame timer and draws its frames through Metal.
        (re.compile(r"(usesBoundedPlayback = image[.]frames[.]count > 1) && image[.]estimatedByteCount > 2 [*] 1_024 [*] 1_024\n( +)(&& image[.]frames[.]allSatisfy[(]CompressedAnimatedFrame[.]canReconstruct[)])"),
         lambda m: f"{m.group(1)} && (metalFeature.isEnabled\n{m.group(2)}|| image.estimatedByteCount > 2 * 1_024 * 1_024 {m.group(3)})"),
        (re.compile(r"layer[.]contents = index[.]map [{] CompressedAnimatedFrame[.]transientImage[(]image[.]frames\[[$]0\][)] [}]"), "present(index, of: image, on: layer)"),
        (re.compile(r"(    private let frameTicker = NativeTimelineDisplayLinkTicker[(][)]\n)"), lambda m: m.group(1) + """    private var metalView: MetalFrameView?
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
"""),
        (re.compile(r"(    func updateNSView[(]_ view: AnimatedImageCanvas, context: Context[)] [{]\n)"), lambda m: m.group(1) + "        view.metalFeature = context.environment.metalFeature\n"),
        (re.compile(r"((?:[lL]ayer|Canvas[.]layer)[?]?[.]contents = )(?!nil)([^\n]+)"), lambda m: f"{m.group(1)}nsLayerContents({m.group(2)})"),
        (re.compile(r"var contentMode: ContentMode = [.]fit [{]"), "var nsContentMode: ContentMode = .fit {"),
        (re.compile(r"view[.]contentMode = contentMode"), "view.nsContentMode = contentMode"),
        (re.compile(r"^( +)contentMode == [.]fill [?]", re.M), lambda m: f"{m.group(1)}nsContentMode == .fill ?"),
    ],
    "ProfileEffectOverlay.swift": [
        (re.compile(r"(        [.]clipped[(][)]\n        [.]allowsHitTesting[(]false[)]\n)"), lambda m: m.group(1) + "        .environment(\\.metalFeature, .profileEffects)\n"),
    ],
}


# DEBUG (issue #90, bug 6): logs every point where a send's animation is dropped, tagged
# [SendTransition] in the device log. Temporary: drop this block once the cause is found.
def _log(message):
    return 'NSLog("%@", "[SendTransition] ' + message + '")'

SEND_TRANSITION_DEBUG_RULES = {
    "ComposerView.swift": [
        (re.compile(r"(                  uploads: model[.]attachmentUploads\n              [)]\n        )else [{] return [}]\n(        model[.]timelineSendTransitionStore[.]register[(]source[)]\n)"),
         lambda m: m.group(1) + "else { " + _log(r"not registered: animates=\(model.animatesMessageSending) awayFromNewest=\(conversation == .thread ? model.isThreadWindowAwayFromNewest : model.hasMoreLaterMessages); if both are fine the composer gave no source") + "; return }\n"
         + "        " + _log(r"registered at \(source.capturedAt): chars=\(source.content?.count ?? -1) textSnapshot=\(source.text != nil) attachments=\(source.attachments.count)") + "\n" + m.group(2)),
    ],
    "ComposerSendTransitionAnchor.swift": [
        (re.compile(r"(        guard let textView,\n              let window = textView[.]window\n        )else [{] return nil [}]\n(        let textArea)"),
         lambda m: m.group(1) + "else { " + _log(r"no field: textView=\(textView != nil) window=\(textView?.window != nil)") + "; return nil }\n" + m.group(2)),
        (re.compile(r"guard textFrame[.]width > 1, textFrame[.]height > 1 else [{] return nil [}]"),
         lambda m: "guard textFrame.width > 1, textFrame.height > 1 else { " + _log(r"field frame too small: \(textFrame)") + "; return nil }"),
        (re.compile(r"(              let textContainer = textView[.]textContainer\n        )else [{] return nil [}]"),
         lambda m: m.group(1) + "else { " + _log(r"text snapshot: no text view, window, layout manager or container") + "; return nil }"),
        (re.compile(r"guard glyphRange[.]length > 0 else [{] return nil [}]"),
         lambda m: "guard glyphRange.length > 0 else { " + _log(r"text snapshot: no glyphs laid out") + "; return nil }"),
        (re.compile(r"guard !drawRect[.]isEmpty else [{] return nil [}]"),
         lambda m: "guard !drawRect.isEmpty else { " + _log(r"text snapshot: empty draw rect, used=\(usedRect) visible=\(textView.visibleRect)") + "; return nil }"),
        (re.compile(r"(\n        [)]) else [{] return nil [}]\n(        return NativeTimelineSendTransitionSource[.]Text[(])"),
         lambda m: m.group(1) + " else { " + _log(r"text snapshot: render failed") + "; return nil }\n" + m.group(2)),
    ],
    "NativeTimelineSendTransition.swift": [
        (re.compile(r"(        guard let overlay = NativeTimelineSendTransitionOverlay[.]holding[(]source[)]\n        )else [{] return [}]"),
         lambda m: m.group(1) + "else { " + _log(r"no overlay: the window has no content view") + "; return }"),
        (re.compile(r"(                  self[.]pending\[source[.]channelID\][?][.]overlay === overlay\n            else [{] return [}]\n)(            self[.]discard[(]source[.]channelID[)]\n)"),
         lambda m: m.group(1) + "            " + _log(r"expired: no matching row arrived within \(Self.lifetime)s") + "\n" + m.group(2)),
        (re.compile(r"(              pending\[message[.]channelID\][?][.]source[.]content[.]map\(NativeEmojiCatalogMetadata[.]replacingShortcodes\(in:\)\) == message[.]content\n        )else [{] return nil [}]"),
         lambda m: m.group(1) + "else { " + _log(r"consume miss at \(now): pending=\(pending[message.channelID] != nil) draft=\(String(reflecting: pending[message.channelID]?.source.content)) message=\(String(reflecting: message.content))") + "; return nil }"),
        (re.compile(r"(              let channelID = parent[.]conversation[.]sendTransitionChannelID\n        )else [{] return [}]"),
         lambda m: m.group(1) + "else { if let id = parent.conversation.sendTransitionChannelID, parent.model.timelineSendTransitionStore.hasPendingSource(for: id) { " + _log(r"update skipped: anchor=\(anchor != nil) conversationChanged=\(preparation.conversationChanged)") + " }; return }"),
        (re.compile(r"(                  row[.]message[.]author[.]id == currentUserID\n            )else [{] continue [}]"),
         lambda m: m.group(1) + "else {\n                if store.hasPendingSource(for: channelID), case let .message(row, _, _) = items[index] {\n                    "
         + _log(r'row \(index) skipped: alreadyShown=\(anchor.recentIdentifiers.contains(items[index].identifier)) nonce=\(row.message.nonce ?? "nil") recentLocal=\(row.message.nonce.map { store.isRecentLocalSend(nonce: $0) } ?? false) mine=\(row.message.author.id == currentUserID)')
         + "\n                }\n                continue\n            }"),
        (re.compile(r"(              case let [.]message[(]row, _, _[)] = items\[index\]\n        )else [{] return nil [}]\n(        let layout = layouts\[index\]\n)"),
         lambda m: m.group(1) + "else { " + _log(r"geometry: animates=\(model?.animatesMessageSending == true) sourceWindow=\(source.window === window) overlayWindow=\(overlay.window === window) rowInRange=\(items.indices.contains(index) && layouts.indices.contains(index))") + "; return nil }\n" + m.group(2)),
        (re.compile(r"guard let target = layout[.]sendTransitionFrame[(]rowWidth: rowFrame[.]width[)] else [{] return nil [}]"),
         lambda m: "guard let target = layout.sendTransitionFrame(rowWidth: rowFrame.width) else { " + _log(r"geometry: the row has no send target frame") + "; return nil }"),
        (re.compile(r"guard convert[(]visibleRect, to: nil[)][.]intersects[(]targetInWindow[)] else [{] return nil [}]"),
         lambda m: "guard convert(visibleRect, to: nil).intersects(targetInWindow) else { " + _log(r"geometry: target off screen, visible=\(convert(visibleRect, to: nil)) target=\(targetInWindow)") + "; return nil }"),
        (re.compile(r"(            omittingAttachments: flyingAttachments[.]subtracting[(]fadingAttachments[)]\n        [)]) else [{] return nil [}]"),
         lambda m: m.group(1) + " else { " + _log(r"geometry: no row content snapshot") + "; return nil }"),
    ],
}
for _name, _rules in SEND_TRANSITION_DEBUG_RULES.items():
    FILE_RULES.setdefault(_name, []).extend(_rules)


# A phone shows no scroll bar, including where the Mac asks for one.
RULES.append((re.compile(r"[.]scrollIndicators\([^\n]*[.]visible[^\n]*\)"), ".scrollIndicators(.hidden)"))


# Compiler warnings that only the phone build raises, mostly Mac optionals and casts that the UIKit
# stand-ins make redundant. Literal text, matched after every rule above.
WARNING_FIXES = {
    "AppModelEvents.swift": [("if let nonce = message.nonce {\n            enrichInteractionResponse", "if message.nonce != nil {\n            enrichInteractionResponse")],
    "AppModelTimelineEvents.swift": [("var cached = messageCache[message.channelID]\n        if message.outboxState", "let cached = messageCache[message.channelID]\n        if message.outboxState")],
    "ThemeServices.swift": [("            let themeAppearance: SakuraCordThemeAppearance = isDark ? .dark : .light\n            let source = SakuraCordThemeRGB(", "            let source = SakuraCordThemeRGB(")],
    "ApplicationCommandEditorView.swift": [
        ("textView.textStorage ?? NSTextStorage(), width:", "textView.textStorage, width:"),
        ("textContainer != nil, textStorage.length ?? 0 > 0", "textStorage.length > 0"),
        ("(textStorage.length ?? 1) - 1", "textStorage.length - 1"),
    ],
    "ChannelContextMenuBridge.swift": [
        ("selectionView.layer.cornerRadius ?? 0", "selectionView.layer.cornerRadius"),
        ("selectionView.layer.cornerCurve ?? .circular", "selectionView.layer.cornerCurve"),
        ("selectionView.layer.maskedCorners ?? []", "selectionView.layer.maskedCorners"),
    ],
    "ForumCardCanvas.swift": [("image.representations.first as? NSBitmapImageRep", "image.representations.first")],
    "EmojiPickerView.swift": [
        ("disableCompletionFeatures(in: textField.currentEditor() as? NSTextView)", "disableCompletionFeatures(in: nil)"),
        ("let editor = textField.currentEditor() as? NSTextView", "let editor: NSTextView? = nil"),
        ("guard let textField = notification.object as? NSTextField else { return }\n            let editor: NSTextView? = nil", "let editor: NSTextView? = nil"),
    ],
    "ForumSearchField.swift": [("        (field.currentEditor() as? NSTextView)?.unmarkText()\n", "")],
    "SelectionFieldSearchInput.swift": [
        ("            if let field = notification.object as? NSTextField, let editor = field.currentEditor() as? NSTextView {\n                editor.applySakuraCordTextSelectionAppearance()\n            }\n", ""),
    ],
    "NativeForumBoardView.swift": [("guard let window else { return }\n        let frameInWindow", "guard window != nil else { return }\n        let frameInWindow")],
    "ToolbarObscuredScrollerInset.swift": [("guard let window else { return false }", "guard window != nil else { return false }")],
    "NativeTimelineCanvasInteractions.swift": [("            alert.runModal()\n", "            _ = alert.runModal()\n")],
    "NativeTimelineCanvasLinkContextMenu.swift": [
        ("displayedText: displayedText) { [weak self] assessment in", "displayedText: displayedText) { assessment in"),
        ("Task { @MainActor [weak self] in\n                        do {\n                            _ = try await NSWorkspace.shared.open(\n                                [confirmedURL],\n                                withApplicationAt: application,\n                                configuration: NSWorkspace.OpenConfiguration()\n                            )\n                        } catch {\n                            self?.presentActionError(error)\n                        }\n",
         "Task { @MainActor in\n                        NSWorkspace.shared.open(\n                            [confirmedURL],\n                            withApplicationAt: application,\n                            configuration: NSWorkspace.OpenConfiguration()\n                        )\n"),
    ],
    "NativeTimelineCorePresentation.swift": [(") ?? baseFont", ")")],
    "NativeTimelineRowPainterMessage.swift": [(") ?? baseFont", ")")],
    "NativeTimelinePeoplePopover.swift": [("window.screen.visibleFrame ?? sourceFrame", "window.screen.visibleFrame")],
    "StableReactionPickerPopover.swift": [("window.screen.visibleFrame ?? NSScreen.main?.visibleFrame ?? sourceFrame", "window.screen.visibleFrame")],
    "ProfileActivityCard.swift": [('Text(start, style: .timer).monospacedDigit() + Text(" elapsed")', 'Text("\\(Text(start, style: .timer).monospacedDigit()) elapsed")')],
    "WindowModalOverlay.swift": [("await NSAnimationContext.runAnimationGroup", "NSAnimationContext.runAnimationGroup")],
    "WorkspaceColumnsHost.swift": [("below.flatMap { subviews.firstIndex(of: $0) } ?? 0", "below.flatMap({ subviews.firstIndex(of: $0) }) ?? 0")],
    "WorkspaceLayoutMotion.swift": [("return NSApp == nil || !model", "return !model")],
}


def transform(text: str, name: str = "") -> str:
    text = REMOVED_IMPORTS.sub("", text.replace("\r\n", "\n"))
    for pattern, replacement in FILE_RULES.get(name, []):
        text = pattern.sub(replacement, text)
    for pattern, replacement in RULES:
        text = pattern.sub(replacement, text)
    text = text.replace("__KEEP", "")
    for old, new in WARNING_FIXES.get(name, []):
        if old not in text:
            print(f"warning fix no longer matches in {name}: {old!r}")
        text = text.replace(old, new)
    # SwiftUI re-exports AppKit on macOS, so files may rely on it implicitly.
    return "import AppKitShim\n" + text


def write_if_changed(path: pathlib.Path, text: str) -> None:
    if not path.exists() or path.read_text() != text:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)


def write_metal_sources(expected: set) -> None:
    sources = {
        "signInLight": MAC / "Resources/SignInLight.metal",
        "welcomePetals": MAC / "Resources/WelcomePetals.metal",
    }
    body = "".join(
        f'    static let {name} = #"""\n{path.read_text().replace(chr(13), "")}\n"""#\n'
        for name, path in sources.items()
    )
    relative = pathlib.Path("MetalSources.swift")
    expected.add(relative)
    write_if_changed(OUT / relative, f"enum SakuraMetalSources {{\n{body}}}\n")


# Mac-only screens with nothing on iOS that opens them.
MAC_ONLY = {
    # Pull request builds install through Sparkle, which a sideloaded app doesn't have.
    pathlib.Path("Views/Settings/PullRequestBuildBrowser.swift"),
}


def main() -> None:
    expected = set()
    write_metal_sources(expected)
    for folder in FOLDERS:
        for source in sorted((MAC / folder).rglob("*.swift")):
            relative = source.relative_to(MAC)
            if relative in MAC_ONLY:
                continue
            override = OVERRIDES / relative
            expected.add(relative)
            text = override.read_text().replace("import AppKit\n", "import AppKitShim\n") if override.exists() else transform(source.read_text(), source.name)
            write_if_changed(OUT / relative, text)
    for stale in OUT.rglob("*.swift"):
        if stale.relative_to(OUT) not in expected:
            stale.unlink()


if __name__ == "__main__":
    main()
