// The widget's @main entry point lives in the SakuraCordLiveActivitiesWidget library; this target only links it.
import SakuraCordLiveActivitiesWidget
import AppIntents
import SakuraCordLiveActivityKit

struct SakuraCordWidgetIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [SakuraCordLiveActivityIntents.self] }
}
