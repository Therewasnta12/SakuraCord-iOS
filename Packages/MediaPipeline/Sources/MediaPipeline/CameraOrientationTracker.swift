@preconcurrency import AVFoundation

/// Keeps a camera's capture connection upright as the phone turns. The newest iPhones capture in
/// portrait and landscape alike, so a fixed angle would be wrong half the time; the system's
/// rotation coordinator reports the right one for each camera and device orientation.
final class CameraOrientationTracker: @unchecked Sendable {
    #if os(iOS)
    private let coordinator: AVCaptureDevice.RotationCoordinator
    private var observation: NSKeyValueObservation?

    /// `queue` is the capture queue, so a later change lands where the session is configured.
    init(camera: AVCaptureDevice, connection: AVCaptureConnection, queue: DispatchQueue) {
        coordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        Self.apply(coordinator.videoRotationAngleForHorizonLevelCapture, to: connection)
        observation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture) { [weak connection] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelCapture
            queue.async { if let connection { Self.apply(angle, to: connection) } }
        }
    }

    private static func apply(_ angle: CGFloat, to connection: AVCaptureConnection) {
        if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }
    #else
    init(camera _: AVCaptureDevice, connection _: AVCaptureConnection, queue _: DispatchQueue) {}
    #endif
}
