//! DEBUG (issue #90, bug 6): logs every point where a send's animation is dropped, tagged
//! [SendTransition] in the device log. Temporary: drop this block once the cause is found.
use crate::rule::{Rule, text};

pub const SEND_TRANSITION_DEBUG_RULES: &[(&str, &[Rule])] = &[
    ("ComposerView.swift", &[
        text(
            r"(                  uploads: model[.]attachmentUploads\n              [)]\n        )else [{] return [}]\n(        model[.]timelineSendTransitionStore[.]register[(]source[)]\n)",
            r#"\g<1>else { NSLog("%@", "[SendTransition] not registered: animates=\(model.animatesMessageSending) awayFromNewest=\(conversation == .thread ? model.isThreadWindowAwayFromNewest : model.hasMoreLaterMessages); if both are fine the composer gave no source"); return }
        NSLog("%@", "[SendTransition] registered at \(source.capturedAt): chars=\(source.content?.count ?? -1) textSnapshot=\(source.text != nil) attachments=\(source.attachments.count)")
\g<2>"#,
        ),
    ]),
    ("ComposerSendTransitionAnchor.swift", &[
        text(
            r"(        guard let textView,\n              let window = textView[.]window\n        )else [{] return nil [}]\n(        let textArea)",
            r#"\g<1>else { NSLog("%@", "[SendTransition] no field: textView=\(textView != nil) window=\(textView?.window != nil)"); return nil }
\g<2>"#,
        ),
        text(
            "guard textFrame[.]width > 1, textFrame[.]height > 1 else [{] return nil [}]",
            r#"guard textFrame.width > 1, textFrame.height > 1 else { NSLog("%@", "[SendTransition] field frame too small: \(textFrame)"); return nil }"#,
        ),
        text(
            r"(              let textContainer = textView[.]textContainer\n        )else [{] return nil [}]",
            r#"\g<1>else { NSLog("%@", "[SendTransition] text snapshot: no text view, window, layout manager or container"); return nil }"#,
        ),
        text(
            "guard glyphRange[.]length > 0 else [{] return nil [}]",
            r#"guard glyphRange.length > 0 else { NSLog("%@", "[SendTransition] text snapshot: no glyphs laid out"); return nil }"#,
        ),
        text(
            "guard !drawRect[.]isEmpty else [{] return nil [}]",
            r#"guard !drawRect.isEmpty else { NSLog("%@", "[SendTransition] text snapshot: empty draw rect, used=\(usedRect) visible=\(textView.visibleRect)"); return nil }"#,
        ),
        text(
            r"(\n        [)]) else [{] return nil [}]\n(        return NativeTimelineSendTransitionSource[.]Text[(])",
            r#"\g<1> else { NSLog("%@", "[SendTransition] text snapshot: render failed"); return nil }
\g<2>"#,
        ),
    ]),
    ("NativeTimelineSendTransition.swift", &[
        text(
            r"(        guard let overlay = NativeTimelineSendTransitionOverlay[.]holding[(]source[)]\n        )else [{] return [}]",
            r#"\g<1>else { NSLog("%@", "[SendTransition] no overlay: the window has no content view"); return }"#,
        ),
        text(
            r"(                  self[.]pending\[source[.]channelID\][?][.]overlay === overlay\n            else [{] return [}]\n)(            self[.]discard[(]source[.]channelID[)]\n)",
            r#"\g<1>            NSLog("%@", "[SendTransition] expired: no matching row arrived within \(Self.lifetime)s")
\g<2>"#,
        ),
        text(
            r"(              pending\[message[.]channelID\][?][.]source[.]content[.]map\(NativeEmojiCatalogMetadata[.]replacingShortcodes\(in:\)\) == message[.]content\n        )else [{] return nil [}]",
            r#"\g<1>else { NSLog("%@", "[SendTransition] consume miss at \(now): pending=\(pending[message.channelID] != nil) draft=\(String(reflecting: pending[message.channelID]?.source.content)) message=\(String(reflecting: message.content))"); return nil }"#,
        ),
        text(
            r"(              let channelID = parent[.]conversation[.]sendTransitionChannelID\n        )else [{] return [}]",
            r#"\g<1>else { if let id = parent.conversation.sendTransitionChannelID, parent.model.timelineSendTransitionStore.hasPendingSource(for: id) { NSLog("%@", "[SendTransition] update skipped: anchor=\(anchor != nil) conversationChanged=\(preparation.conversationChanged)") }; return }"#,
        ),
        text(
            r"(                  row[.]message[.]author[.]id == currentUserID\n            )else [{] continue [}]",
            r#"\g<1>else {
                if store.hasPendingSource(for: channelID), case let .message(row, _, _) = items[index] {
                    NSLog("%@", "[SendTransition] row \(index) skipped: alreadyShown=\(anchor.recentIdentifiers.contains(items[index].identifier)) nonce=\(row.message.nonce ?? "nil") recentLocal=\(row.message.nonce.map { store.isRecentLocalSend(nonce: $0) } ?? false) mine=\(row.message.author.id == currentUserID)")
                }
                continue
            }"#,
        ),
        text(
            r"(              case let [.]message[(]row, _, _[)] = items\[index\]\n        )else [{] return nil [}]\n(        let layout = layouts\[index\]\n)",
            r#"\g<1>else { NSLog("%@", "[SendTransition] geometry: animates=\(model?.animatesMessageSending == true) sourceWindow=\(source.window === window) overlayWindow=\(overlay.window === window) rowInRange=\(items.indices.contains(index) && layouts.indices.contains(index))"); return nil }
\g<2>"#,
        ),
        text(
            "guard let target = layout[.]sendTransitionFrame[(]rowWidth: rowFrame[.]width[)] else [{] return nil [}]",
            r#"guard let target = layout.sendTransitionFrame(rowWidth: rowFrame.width) else { NSLog("%@", "[SendTransition] geometry: the row has no send target frame"); return nil }"#,
        ),
        text(
            "guard convert[(]visibleRect, to: nil[)][.]intersects[(]targetInWindow[)] else [{] return nil [}]",
            r#"guard convert(visibleRect, to: nil).intersects(targetInWindow) else { NSLog("%@", "[SendTransition] geometry: target off screen, visible=\(convert(visibleRect, to: nil)) target=\(targetInWindow)"); return nil }"#,
        ),
        text(
            r"(            omittingAttachments: flyingAttachments[.]subtracting[(]fadingAttachments[)]\n        [)]) else [{] return nil [}]",
            r#"\g<1> else { NSLog("%@", "[SendTransition] geometry: no row content snapshot"); return nil }"#,
        ),
    ]),
];
