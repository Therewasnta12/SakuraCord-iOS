import AVFAudio
import Foundation
import Testing
@testable import MediaPipeline

@MainActor
struct SpatialAudioGraphTests {
    private static func toneURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000))
        buffer.frameLength = 48_000
        try file.write(from: buffer)
        return url
    }

    private func outputNode(of node: AVAudioNode, in engine: AVAudioEngine) -> AVAudioNode? {
        engine.outputConnectionPoints(for: node, outputBus: 0).first?.node
    }

    /// Rewiring the sound's path must leave the main mixer feeding the hardware, or every sound is silent.
    @Test(arguments: [false, true])
    func soundKeepsMainMixerConnectedToOutput(spatial: Bool) throws {
        let player = try #require(SpatialSoundPlayer(contentsOf: try Self.toneURL()))
        player.connectGraph(spatial: spatial)
        #expect(outputNode(of: player.engine.mainMixerNode, in: player.engine) === player.engine.outputNode)
    }

    /// A stopped engine (call, route change) must clear isPlaying, not leave a sound that never ends.
    @Test
    func soundReportsStopWhenEngineConfigurationChanges() async throws {
        let player = try #require(SpatialSoundPlayer(contentsOf: try Self.toneURL()))
        // Offline rendering lets the engine run without an output device.
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        try player.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        player.numberOfLoops = -1
        player.play()
        #expect(player.isPlaying)
        // Looping sounds restart on the new configuration; one-shots stop.
        player.numberOfLoops = 0
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: player.engine)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!player.isPlaying)
    }

    /// The voice message graph follows the route in both directions, not only into spatial.
    @Test
    func voiceMessageGraphFollowsRouteChanges() throws {
        let player = try VoiceMessagePlayer(fileURL: try Self.toneURL())
        let engine = player.engine
        player.applySpatialization(true)
        #expect(outputNode(of: engine.mainMixerNode, in: engine) === player.monoMixer)
        #expect(outputNode(of: player.environment, in: engine) === engine.outputNode)
        player.applySpatialization(false)
        #expect(outputNode(of: engine.mainMixerNode, in: engine) === engine.outputNode)
        player.applySpatialization(true)
        #expect(outputNode(of: engine.mainMixerNode, in: engine) === player.monoMixer)
    }
}
