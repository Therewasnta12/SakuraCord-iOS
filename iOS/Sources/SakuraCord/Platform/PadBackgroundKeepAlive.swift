@testable import SakuraCordCore
import AVFAudio
import SwiftUI

/// iOS suspends a backgrounded app and the Gateway with it, so no message could post a
/// notification. A silent looping player under the `audio` background mode keeps it running.
@MainActor
final class PadBackgroundKeepAlive {
    static let shared = PadBackgroundKeepAlive()
    static let enabledKey = "dev.sakuracord.background-connection"

    private var player: AVAudioPlayer?

    func setRunning(_ running: Bool) {
        guard running else {
            player?.stop()
            player = nil
            return
        }
        guard player == nil, UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true else { return }
        let session = AVAudioSession.sharedInstance()
        // A call's playAndRecord session already keeps the app alive; don't replace it.
        guard session.category != .playAndRecord else { return }
        try? session.setCategory(.playback, options: .mixWithOthers)
        try? session.setActive(true)
        guard let player = try? AVAudioPlayer(data: Self.silence) else { return }
        player.numberOfLoops = -1
        player.volume = 0
        player.play()
        self.player = player
    }

    /// One second of 8 kHz 16-bit mono PCM silence in a WAV container.
    private static let silence: Data = {
        let samples = 8_000
        var wav = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        wav.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + samples * 2))
        wav.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1)); append(UInt32(8_000)); append(UInt32(16_000))
        append(UInt16(2)); append(UInt16(16))
        wav.append(contentsOf: Array("data".utf8)); append(UInt32(samples * 2))
        wav.append(Data(count: samples * 2))
        return wav
    }()
}

/// Lets someone who would rather save battery have iOS suspend the app again.
struct PadBackgroundConnectionSection: View {
    @AppStorage(PadBackgroundKeepAlive.enabledKey) private var staysConnected = true

    var body: some View {
        Section {
            Toggle("Stay connected in the background", isOn: $staysConnected)
        } footer: {
            Text("Keeps SakuraCord running after you leave it, so messages and calls can reach you. Turning this off saves battery, but they won't arrive until you open the app again. Calls you're already in keep going.")
        }
    }
}
