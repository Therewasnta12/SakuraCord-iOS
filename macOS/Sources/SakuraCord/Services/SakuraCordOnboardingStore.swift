import Foundation
import SakuraCordModels

enum SakuraCordOnboardingStore {
    private static let completionKey = "dev.sakuracord.onboarding-completed"

    /// Run before startup services write preferences so an existing installation
    /// is grandfathered in, while an unfinished new installation stays pending.
    static func registerInstallation() {
        let defaults = PRBuildProfile.defaults
        guard defaults.object(forKey: completionKey) == nil,
              let bundleID = Bundle.main.bundleIdentifier
        else { return }
        let existingPreferences = defaults.persistentDomain(forName: SakuraCordStorageProfile.current.preferencesSuiteName ?? bundleID) ?? [:]
        // AppKit can record system preferences even before the app delegate is
        // initialized. Those alone do not establish a previous SakuraCord run.
        let hasExistingInstallation = existingPreferences.keys.contains { key in
            !key.hasPrefix("NS") && !key.hasPrefix("Apple") && !key.hasPrefix("com.apple.")
        }
        defaults.set(hasExistingInstallation, forKey: completionKey)
    }

    static var needsThemeSetup: Bool {
        !PRBuildProfile.defaults.bool(forKey: completionKey)
    }

    private static let setupPendingKey = "dev.sakuracord.setup-pending"

    /// Decided on first read and kept, so a new install that quits halfway is asked again
    /// while an existing one never is.
    static var isSetupPending: Bool {
        get {
            if let pending = PRBuildProfile.defaults.object(forKey: setupPendingKey) as? Bool { return pending }
            let pending = needsThemeSetup
            PRBuildProfile.defaults.set(pending, forKey: setupPendingKey)
            return pending
        }
        set { PRBuildProfile.defaults.set(newValue, forKey: setupPendingKey) }
    }

    private static let legalAcknowledgedKey = "dev.sakuracord.legal-notice-acknowledged-version"

    /// Differs for every install, so each one asks again. Dev and nightly builds
    /// share one version string, but each has a new binary.
    private static var installedVersion: String {
        let info = Bundle.main.infoDictionary
        let builtAt = Bundle.main.executableURL
            .flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        // Release builds all report version 1.0 (1); only the stamped tag tells them apart.
        let tag = info?["SakuraCordReleaseTag"] ?? ""
        // iOS puts every install in a new container, so the path also catches the same IPA installed again.
        return "\(info?["CFBundleShortVersionString"] ?? "")+\(info?["CFBundleVersion"] ?? "")+\(tag)+\(builtAt?.timeIntervalSince1970 ?? 0)+\(Bundle.main.bundlePath)"
    }

    static var needsLegalAcknowledgement: Bool {
        PRBuildProfile.defaults.string(forKey: legalAcknowledgedKey) != installedVersion
    }

    static let legalAcknowledgedNotification = Notification.Name("dev.sakuracord.legal-acknowledged")

    static func acknowledgeLegalNotice() {
        PRBuildProfile.defaults.set(installedVersion, forKey: legalAcknowledgedKey)
        NotificationCenter.default.post(name: legalAcknowledgedNotification, object: nil)
    }

    static func complete() {
        PRBuildProfile.defaults.set(true, forKey: completionKey)
    }
}
