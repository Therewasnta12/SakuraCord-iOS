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
        for channel in 0 ..< 2 {
            for frame in 0 ..< 48_000 { buffer.floatChannelData![channel][frame] = 0.5 * sin(Float(frame) * 2 * .pi * 440 / 48_000) }
        }
        try file.write(from: buffer)
        return url
    }

    /// Every destination the node feeds, so a stale extra connection is seen too.
    private func outputs(of node: AVAudioNode, in engine: AVAudioEngine) -> [AVAudioNode] {
        engine.outputConnectionPoints(for: node, outputBus: 0).compactMap(\.node)
    }

    private func expect(_ node: AVAudioNode, feeds target: AVAudioNode, in engine: AVAudioEngine) {
        let destinations = outputs(of: node, in: engine)
        #expect(destinations.count == 1 && destinations.first === target)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test
    func soundKeepsTheFileContent() throws {
        let player = try #require(SpatialSoundPlayer(contentsOf: try Self.toneURL()))
        let samples = UnsafeBufferPointer(start: player.buffer.floatChannelData![0], count: Int(player.buffer.frameLength))
        #expect((samples.map(abs).max() ?? 0) > 0.4)
    }

    /// Rewiring the sound's path must leave the main mixer feeding the hardware, or every sound is silent.
    @Test(arguments: [false, true])
    func soundKeepsMainMixerConnectedToOutput(spatial: Bool) throws {
        let player = try #require(SpatialSoundPlayer(contentsOf: try Self.toneURL()))
        player.connectGraph(spatial: spatial)
        expect(player.engine.mainMixerNode, feeds: player.engine.outputNode, in: player.engine)
    }

    /// The graph is wired when the player is made, so the first play only starts the engine.
    @Test
    func soundIsWiredBeforeItsFirstPlay() throws {
        let player = try #require(SpatialSoundPlayer(contentsOf: try Self.toneURL()))
        expect(player.playerNode, feeds: player.engine.mainMixerNode, in: player.engine)
    }

    /// A call or route change stops the engine; a sound still playing restarts on the new route instead of going silent.
    @Test(arguments: [0, -1])
    func soundRestartsWhenEngineConfigurationChanges(loops: Int) async throws {
        let player = try #require(SpatialSoundPlayer(contentsOf: try Self.toneURL()))
        // Offline rendering lets the engine run without an output device; it needs the engine unprepared.
        player.engine.stop()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        try player.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        player.numberOfLoops = loops
        player.play()
        let started = player.generation
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: player.engine)
        await waitUntil { player.generation != started }
        #expect(player.generation != started)
        #expect(player.isPlaying && player.playerNode.isPlaying)
    }

    /// The voice message graph follows the route in both directions, with no stale connection left behind.
    @Test
    func voiceMessageGraphFollowsRouteChanges() throws {
        let player = try VoiceMessagePlayer(fileURL: try Self.toneURL())
        let engine = player.engine
        player.applySpatialization(true)
        expect(engine.mainMixerNode, feeds: player.monoMixer, in: engine)
        expect(player.environment, feeds: engine.outputNode, in: engine)
        player.applySpatialization(false)
        expect(engine.mainMixerNode, feeds: engine.outputNode, in: engine)
        player.applySpatialization(true)
        expect(engine.mainMixerNode, feeds: player.monoMixer, in: engine)
    }
}
