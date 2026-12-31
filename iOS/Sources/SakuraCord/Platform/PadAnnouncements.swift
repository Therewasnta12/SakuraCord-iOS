@testable import SakuraCordCore
import CryptoKit
import UIKit
import UserNotifications

/// The developer's announcements, left on the ntfy.sh relay. Anyone can post there, so only messages signed
/// with the developer's key are shown. There is no push server: they arrive on activation or background refresh.
enum PadAnnouncements {
    private nonisolated static let relay = URL(
        string: "https://ntfy.sh/sakuraannounce-38e32116af980c998d3bc932/json?poll=1&since=all")!
    private nonisolated static let publicKey = "qu13XOpn+gpdiVTTOrhG8Eaji7m+il42GdA6hwD33Kk="
    private nonisolated static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    private static let seenKey = "dev.sakuracord.announcement.seen"
    private static let notifiedKey = "dev.sakuracord.announcement.notified"
    private static var window: UIWindow?

    nonisolated struct Message: Decodable {
        let date: Double
        let title: String
        let body: String
    }

    private nonisolated struct Event: Decodable {
        let message: String?
    }

    /// The newest properly signed announcement from the last week in the relay's line-per-event answer.
    nonisolated static func newest(in answer: Data, publicKey: String = publicKey, now: Date = .now) -> Message? {
        guard let raw = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return nil }
        return answer.split(separator: UInt8(ascii: "\n")).compactMap { line -> Message? in
            guard let text = (try? JSONDecoder().decode(Event.self, from: line))?.message,
                  let data = Data(base64Encoded: text), data.count > 64,
                  key.isValidSignature(data.prefix(64), for: data.dropFirst(64)),
                  let message = try? JSONDecoder().decode(Message.self, from: data.dropFirst(64)),
                  now.timeIntervalSince1970 - message.date < lifetime
            else { return nil }
            return message
        }
        .max { $0.date < $1.date }
    }

    /// Shows an unseen announcement, as an alert when the app is in front and a notification otherwise.
    /// Nothing before the terms are accepted; the next activation tries again.
    static func check() async {
        guard !SakuraCordOnboardingStore.needsLegalAcknowledgement else { return }
        let request = URLRequest(url: relay, cachePolicy: .reloadIgnoringLocalCacheData)
        guard let (answer, _) = try? await URLSession.shared.data(for: request),
              let message = newest(in: answer), message.date > UserDefaults.standard.double(forKey: seenKey)
        else { return }
        if UIApplication.shared.applicationState == .background {
            await notify(message)
        } else {
            present(message)
        }
    }

    private static func notify(_ message: Message) async {
        guard message.date > UserDefaults.standard.double(forKey: notifiedKey) else { return }
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        let request = UNNotificationRequest(identifier: "announcement", content: content, trigger: nil)
        guard (try? await UNUserNotificationCenter.current().add(request)) != nil else { return }
        UserDefaults.standard.set(message.date, forKey: notifiedKey)
    }

    /// In a window of its own, so it covers sheets without stopping the app presenting one underneath.
    private static func present(_ message: Message) {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
              .first(where: { $0.activationState == .foregroundActive })
        else { return }
        let source = scene.keyWindow
        source?.endEditing(true)
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .alert + 1
        overlay.tintColor = source?.tintColor
        overlay.overrideUserInterfaceStyle = source?.traitCollection.userInterfaceStyle ?? .unspecified
        overlay.rootViewController = UIViewController()
        window = overlay
        overlay.makeKeyAndVisible()
        let alert = UIAlertController(title: message.title, message: message.body, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            UserDefaults.standard.set(message.date, forKey: seenKey)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["announcement"])
            window?.isHidden = true
            window = nil
            source?.makeKey()
        })
        overlay.rootViewController?.present(alert, animated: true)
    }
}
