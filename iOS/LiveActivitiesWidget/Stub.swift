import AppIntents
import SakuraCordLiveActivityKit

struct SakuraCordWidgetIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [SakuraCordLiveActivityIntents.self] }
}
