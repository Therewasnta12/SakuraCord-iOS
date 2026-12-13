@preconcurrency import AVFoundation
import Foundation

/// Whether audio should be spatialized: the experimental setting is on and audio is leaving through AirPods.
public enum AirPodsRoute {
    /// Also read by the video shim in iOS/Sources/AppKit/Controls.swift.
    public static let defaultsKey = "dev.sakuracord.audio.spatial-airpods"

    public static var isActive: Bool {
        #if os(iOS)
        // Spatial audio is only on for the user's AirPods-class Bluetooth output when they have it enabled for them.
        UserDefaults.standard.bool(forKey: defaultsKey) && AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            ($0.portType == .bluetoothA2DP || $0.portType == .bluetoothLE) && $0.isSpatialAudioEnabled
        }
        #else
        false
        #endif
    }
}

/// Plays one short sound from a buffer, standing in for AVAudioPlayer so the
/// mix can be placed in front of the listener on AirPods. Every other route,
/// and every other platform, plays it as plain stereo.
@MainActor
public final class SpatialSoundPlayer {
    public let duration: TimeInterval
    /// -1 loops until stopped; anything else plays once.
    public var numberOfLoops = 0
    public private(set) var isPlaying = false

    let buffer: AVAudioPCMBuffer
    let engine = AVAudioEngine()
    let playerNode = AVAudioPlayerNode()
    private let monoMixer = AVAudioMixerNode()
    private let environment = AVAudioEnvironmentNode()
    private(set) var generation = 0

    /// Nil when the file cannot be decoded; Ogg Opus, for one, is decoded by AVAudioFile but not by AVAudioPlayer.
    public init?(contentsOf url: URL) {
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
              file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil
        else { return nil }
        self.buffer = buffer
        duration = Double(file.length) / file.processingFormat.sampleRate
        engine.attach(playerNode)
        engine.attach(monoMixer)
        engine.attach(environment)
        environment.renderingAlgorithm = .HRTFHQ
        environment.outputType = .headphones
        monoMixer.position = AVAudio3DPoint(x: 0, y: 0, z: -1.5)
        // Wired and prepared up front so the first play doesn't pay for the setup.
        connectGraph(spatial: AirPodsRoute.isActive)
        engine.prepare()
        // A call, an unplugged output or a route change stops the engine under us; start over on the new route.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.engineChanged() } }
    }

    private var observer: (any NSObjectProtocol)?

    isolated deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    private func engineChanged() {
        if isPlaying { play() }
    }

    /// Starts from the beginning.
    public func play() {
        // The engine stays prepared between sounds; only the node restarts.
        generation += 1
        playerNode.stop()
        let token = generation
        do {
            connectGraph(spatial: AirPodsRoute.isActive)
            if !engine.isRunning { try engine.start() }
        } catch {
            isPlaying = false
            return
        }
        playerNode.scheduleBuffer(
            buffer, at: nil, options: numberOfLoops == -1 ? .loops : [], completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor in if self?.generation == token { self?.stop() } }
        }
        playerNode.play()
        isPlaying = true
    }

    public func stop() {
        generation += 1
        playerNode.stop()
        engine.stop()
        isPlaying = false
    }

    func connectGraph(spatial: Bool) {
        // The main mixer keeps its link to the output, so only the nodes feeding it are rewired.
        for node in [playerNode, monoMixer, environment] { engine.disconnectNodeOutput(node) }
        if spatial {
            // The environment node spatializes mono only, and renders at the
            // output's rate; any other input rate comes out as fuzz.
            engine.connect(playerNode, to: monoMixer, format: buffer.format)
            engine.connect(monoMixer, to: environment, format: AVAudioFormat(standardFormatWithSampleRate: engine.outputNode.outputFormat(forBus: 0).sampleRate, channels: 1))
            engine.connect(environment, to: engine.mainMixerNode, format: nil)
            return
        }
        engine.connect(playerNode, to: engine.mainMixerNode, format: buffer.format)
    }
}
