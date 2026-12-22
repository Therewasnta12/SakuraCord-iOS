//! Compiler warnings that only the phone build raises, mostly Mac optionals and casts that the UIKit
//! stand-ins make redundant. Literal text, matched after every rule above.

pub const WARNING_FIXES: &[(&str, &[(&str, &str)])] = &[
    ("AppModelEvents.swift", &[
        (r"if let nonce = message.nonce {
            enrichInteractionResponse", r"if message.nonce != nil {
            enrichInteractionResponse"),
    ]),
    ("AppModelTimelineEvents.swift", &[
        (r"var cached = messageCache[message.channelID]
        if message.outboxState", r"let cached = messageCache[message.channelID]
        if message.outboxState"),
    ]),
    ("ThemeServices.swift", &[
        (r"            let themeAppearance: SakuraCordThemeAppearance = isDark ? .dark : .light
            let source = SakuraCordThemeRGB(", "            let source = SakuraCordThemeRGB("),
    ]),
    ("ApplicationCommandEditorView.swift", &[
        ("textView.textStorage ?? NSTextStorage(), width:", "textView.textStorage, width:"),
        ("textContainer != nil, textStorage.length ?? 0 > 0", "textStorage.length > 0"),
        ("(textStorage.length ?? 1) - 1", "textStorage.length - 1"),
    ]),
    ("ChannelContextMenuBridge.swift", &[
        ("selectionView.layer.cornerRadius ?? 0", "selectionView.layer.cornerRadius"),
        ("selectionView.layer.cornerCurve ?? .circular", "selectionView.layer.cornerCurve"),
        ("selectionView.layer.maskedCorners ?? []", "selectionView.layer.maskedCorners"),
    ]),
    ("ForumCardCanvas.swift", &[
        ("image.representations.first as? NSBitmapImageRep", "image.representations.first"),
    ]),
    ("EmojiPickerView.swift", &[
        ("disableCompletionFeatures(in: textField.currentEditor() as? NSTextView)", "disableCompletionFeatures(in: nil)"),
        ("let editor = textField.currentEditor() as? NSTextView", "let editor: NSTextView? = nil"),
        (r"guard let textField = notification.object as? NSTextField else { return }
            let editor: NSTextView? = nil", "let editor: NSTextView? = nil"),
    ]),
    ("ForumSearchField.swift", &[
        (r"        (field.currentEditor() as? NSTextView)?.unmarkText()
", ""),
    ]),
    ("SelectionFieldSearchInput.swift", &[
        (r"            if let field = notification.object as? NSTextField, let editor = field.currentEditor() as? NSTextView {
                editor.applySakuraCordTextSelectionAppearance()
            }
", ""),
    ]),
    ("NativeForumBoardView.swift", &[
        (r"guard let window else { return }
        let frameInWindow", r"guard window != nil else { return }
        let frameInWindow"),
    ]),
    ("ToolbarObscuredScrollerInset.swift", &[
        ("guard let window else { return false }", "guard window != nil else { return false }"),
    ]),
    ("NativeTimelineCanvasInteractions.swift", &[
        (r"            alert.runModal()
", r"            _ = alert.runModal()
"),
    ]),
    ("NativeTimelineCanvasLinkContextMenu.swift", &[
        ("displayedText: displayedText) { [weak self] assessment in", "displayedText: displayedText) { assessment in"),
        (r"Task { @MainActor [weak self] in
                        do {
                            _ = try await NSWorkspace.shared.open(
                                [confirmedURL],
                                withApplicationAt: application,
                                configuration: NSWorkspace.OpenConfiguration()
                            )
                        } catch {
                            self?.presentActionError(error)
                        }
", r"Task { @MainActor in
                        NSWorkspace.shared.open(
                            [confirmedURL],
                            withApplicationAt: application,
                            configuration: NSWorkspace.OpenConfiguration()
                        )
"),
    ]),
    ("NativeTimelineCorePresentation.swift", &[
        (") ?? baseFont", ")"),
    ]),
    ("NativeTimelineRowPainterMessage.swift", &[
        (") ?? baseFont", ")"),
    ]),
    ("NativeTimelinePeoplePopover.swift", &[
        ("window.screen.visibleFrame ?? sourceFrame", "window.screen.visibleFrame"),
    ]),
    ("StableReactionPickerPopover.swift", &[
        ("window.screen.visibleFrame ?? NSScreen.main?.visibleFrame ?? sourceFrame", "window.screen.visibleFrame"),
    ]),
    ("ProfileActivityCard.swift", &[
        (r#"Text(start, style: .timer).monospacedDigit() + Text(" elapsed")"#, r#"Text("\(Text(start, style: .timer).monospacedDigit()) elapsed")"#),
    ]),
    ("WindowModalOverlay.swift", &[
        ("await NSAnimationContext.runAnimationGroup", "NSAnimationContext.runAnimationGroup"),
    ]),
    ("WorkspaceColumnsHost.swift", &[
        ("below.flatMap { subviews.firstIndex(of: $0) } ?? 0", "below.flatMap({ subviews.firstIndex(of: $0) }) ?? 0"),
    ]),
    ("WorkspaceLayoutMotion.swift", &[
        ("return NSApp == nil || !model", "return !model"),
    ]),
];
