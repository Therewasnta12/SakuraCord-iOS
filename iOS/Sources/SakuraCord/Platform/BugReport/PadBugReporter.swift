import AppKitShim
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI
import UIKit

extension Notification.Name {
    /// Posted by the window that was shaken.
    static let padShake = Notification.Name("dev.sakuracord.shake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake, !hasTypingToUndo {
            NotificationCenter.default.post(name: .padShake, object: self)
        }
        // The event carries on up to UIApplication, which is what offers Undo.
        super.motionEnded(motion, with: event)
    }

    private var hasTypingToUndo: Bool {
        guard UIAccessibility.isShakeToUndoEnabled, let field = firstResponder, field is UITextInput,
              let undo = field.undoManager
        else { return false }
        return undo.canUndo || undo.canRedo
    }
}

/// Shows the bug report sheet in a window of its own, so it covers sheets and full-screen covers
/// without disturbing whatever is presented beneath it.
enum PadBugReporter {
    static let shakeKey = "shakeToReportBug"
    /// The Settings page last shown, for the report's screen name.
    static var settingsPage = ""
    private static var window: UIWindow?

    static var isShakeEnabled: Bool {
        UserDefaults.standard.object(forKey: shakeKey) as? Bool ?? true
    }

    /// Names the kind of screen only: server, channel and people's names stay on the phone.
    static func screen(of model: AppModel, showsSettings: Bool) -> String {
        if showsSettings { return "Settings (\(settingsPage))" }
        if model.friends.isPresented { return "Friends" }
        if let channel = model.selectedChannel, model.selectedChannelID != nil,
           !PadLayout.forModel(model).drawerIsOpen {
            return "Conversation (\(channel.kind.rawValue))"
        }
        return model.selectedGuildID == nil ? "Direct Messages list" : "Server channel list"
    }

    static func present(screen: String, startsAtForm: Bool = false, in scene: UIWindowScene? = nil) {
        guard window == nil,
              let scene = scene ?? UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })
        else { return }
        let source = scene.keyWindow
        source?.endEditing(true)

        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .alert + 1
        overlay.tintColor = source?.tintColor
        overlay.overrideUserInterfaceStyle = source?.traitCollection.userInterfaceStyle ?? .unspecified
        let host = UIHostingController(rootView: PadBugReportHost(screen: screen, startsAtForm: startsAtForm) {
            window?.isHidden = true
            window = nil
            source?.makeKey()
        })
        host.view.backgroundColor = .clear
        overlay.rootViewController = host
        window = overlay
        overlay.makeKeyAndVisible()
    }
}
