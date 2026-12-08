// The @main entry point lives in the SakuraCordPad library; this target only links it.
import SakuraCordPad
import AppIntents
import SakuraCordLiveActivityKit

/// Live Activity buttons run their intents in the app, which finds them through this package.
struct SakuraCordPhoneIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [SakuraCordLiveActivityIntents.self] }
}
