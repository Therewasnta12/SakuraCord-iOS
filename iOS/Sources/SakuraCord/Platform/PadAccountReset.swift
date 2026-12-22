@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// Sign Out and Reset App, at the foot of the phone's account page.
struct PadAccountDangerSection: View {
    let model: AppModel
    @State private var confirmsSignOut = false
    @State private var confirmsReset = false

    var body: some View {
        Section {
            Button("Sign Out", role: .destructive) { confirmsSignOut = true }
                .confirmationDialog("Sign out of this account?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { Task { await model.logout() } }
                }
            Button("Reset App", role: .destructive) { confirmsReset = true }
                .confirmationDialog("Erase everything and start over?", isPresented: $confirmsReset, titleVisibility: .visible) {
                    Button("Reset App", role: .destructive) { Task { await reset() } }
                }
        } footer: {
            Text("Reset App signs out every account, erases all settings and data, and starts again from setup.")
        }
    }

    private func reset() async {
        for account in model.savedAccounts where account.accountID != model.activeAccountID {
            await model.logout(accountID: account.accountID)
        }
        await model.logout()
        let defaults = PRBuildProfile.defaults
        for key in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: key) }
        if let bundleID = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: bundleID) }
        // The onboarding flag is then unset, so setup runs again.
        defaults.set(false, forKey: "dev.sakuracord.onboarding-completed")
        URLCache.shared.removeAllCachedResponses()
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        for directory in caches {
            for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}
