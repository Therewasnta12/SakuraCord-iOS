import SwiftUI

/// The experimental "Metal hardware acceleration" switches. `timeline` is the original
/// master toggle (its stored key is kept so an earlier choice survives); the others only
/// apply while it is on, and each defaults to on.
enum MetalFeature: String, CaseIterable {
    case timeline
    case animatedMedia
    case profileEffects
    case profileDecorations

    static let masterKey = "settings.experiments.timelineGPUDrawing"

    var key: String { self == .timeline ? Self.masterKey : "settings.experiments.metal.\(rawValue)" }

    var isEnabled: Bool {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Self.masterKey) else { return false }
        return self == .timeline || defaults.object(forKey: key) as? Bool ?? true
    }
}

private struct MetalFeatureKey: EnvironmentKey {
    static let defaultValue = MetalFeature.animatedMedia
}

extension EnvironmentValues {
    /// Which toggle governs the animated images below this view.
    var metalFeature: MetalFeature {
        get { self[MetalFeatureKey.self] }
        set { self[MetalFeatureKey.self] = newValue }
    }
}
