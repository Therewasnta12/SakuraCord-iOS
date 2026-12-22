@testable import SakuraCordCore
import AVFoundation
import SakuraCordLiveActivityKit
import SakuraCordModels

/// Drives the Live Activity buttons through the app's own voice stack.
final class AppModelCallController: VoiceCallControlling {
    private weak var model: AppModel?

    init(model: AppModel) {
        self.model = model
    }

    // The model flips its state before it awaits the network, so lifting the throttle first lets that change through at once.
    func toggleMute() async { LiveActivityManager.shared.reconcileForTap(); await model?.toggleVoiceMute() }
    func toggleDeafen() async { LiveActivityManager.shared.reconcileForTap(); await model?.toggleVoiceDeafen() }
    func toggleCamera() async { LiveActivityManager.shared.reconcileForTap(); await model?.toggleCamera() }

    /// iOS owns routing, so the loudspeaker is the one choice an app can make itself; the rest belong to the system picker.
    func toggleSpeaker() async {
        let session = AVAudioSession.sharedInstance()
        try? session.overrideOutputAudioPort(Self.isSpeakerOn ? .none : .speaker)
        LiveActivityManager.shared.reconcileForTap()
    }

    func toggleParticipants() async { LiveActivityManager.shared.toggleParticipants() }

    static var isSpeakerOn: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }

    func leaveCall() async { await model?.leaveVoice() }

    func acceptCall(id: String) async {
        if let model, let call = incomingCall(id) { await model.acceptPrivateCall(call) }
    }

    func declineCall(id: String) async {
        if let model, let call = incomingCall(id) { await model.declinePrivateCall(call) }
    }

    private func incomingCall(_ id: String) -> PrivateCall? {
        model?.incomingPrivateCalls.first { $0.channelID.description == id }
    }
}
