import Foundation

// The shared sources were written for Swift packages, which synthesise `Bundle.module`; the app target's resources are in the main bundle.
extension Bundle {
    nonisolated static var module: Bundle { .main }
}
