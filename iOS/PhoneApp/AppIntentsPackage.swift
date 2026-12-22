import AppIntents
import SakuraCordCore
import SakuraCordLiveActivityKit

/// The app finds the intents in its linked modules, such as the Live Activity buttons', through this package.
struct SakuraCordPhoneIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [SakuraCordCoreIntents.self, SakuraCordLiveActivityIntents.self] }
}
