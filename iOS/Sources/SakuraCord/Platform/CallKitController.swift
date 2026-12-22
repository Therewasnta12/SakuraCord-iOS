@testable import SakuraCordCore
import CallKit
import Observation
import SakuraCordModels

/// Shows a direct-message call in the system's call UI, the green call pill and the lock screen, while the app runs.
/// A call that arrives while the app is suspended or closed cannot ring: that takes a VoIP push, which only Discord's own app receives.
@MainActor
final class CallKitController: NSObject {
    static let shared = CallKitController()

    private struct State: Equatable {
        struct Ring: Equatable {
            var id: String
            var callerName: String
        }

        var ongoing: String?
        var ongoingName = ""
        var isMuted = false
        var rings: [Ring] = []

        init(_ model: AppModel) {
            let me = model.currentUser
            rings = model.incomingPrivateCalls.map { call in
                let channel = model.messagePresentationChannelsByID[call.channelID]
                let callerID = call.ongoingRings.first { $0.recipientID == me?.id }?.senderID
                let caller = callerID.flatMap { id in channel?.recipients.first { $0.id == id } }
                return Ring(id: call.channelID.description, callerName: caller?.displayName ?? channel?.name ?? "SakuraCord")
            }
            if [.connected, .reconnecting].contains(model.voiceSessionState),
               let channel = model.activeVoiceChannel, channel.guildID == nil {
                ongoing = channel.id.description
                ongoingName = channel.name.isEmpty
                    ? channel.recipients.map(\.displayName).joined(separator: ", ") : channel.name
                isMuted = model.isVoiceMuted
            }
        }
    }

    private weak var model: AppModel?
    private let provider: CXProvider = {
        let configuration = CXProviderConfiguration()
        configuration.supportsVideo = false
        configuration.maximumCallGroups = 1
        configuration.maximumCallsPerCallGroup = 1
        configuration.supportedHandleTypes = [.generic]
        configuration.includesCallsInRecents = false
        return CXProvider(configuration: configuration)
    }()
    private let controller = CXCallController()
    /// The system's identity for each call the app has reported, by channel ID.
    private var calls: [String: UUID] = [:]
    /// Calls reported as ringing and not yet answered.
    private var ringing: Set<String> = []
    private var lastState: State?

    func start(model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        provider.setDelegate(self, queue: .main)
        Task {
            for await state in Observations({ @MainActor in State(model) }) where state != lastState {
                lastState = state
                apply(state)
            }
        }
    }

    private func apply(_ state: State) {
        for ring in state.rings where calls[ring.id] == nil && ring.id != state.ongoing {
            let uuid = UUID()
            calls[ring.id] = uuid
            ringing.insert(ring.id)
            provider.reportNewIncomingCall(with: uuid, update: update(name: ring.callerName)) { [weak self] error in
                guard error != nil else { return }
                Task { @MainActor in self?.forget(ring.id) }
            }
        }
        if let id = state.ongoing {
            if let uuid = calls[id] {
                if ringing.remove(id) != nil { request(CXAnswerCallAction(call: uuid)) }
                request(CXSetMutedCallAction(call: uuid, muted: state.isMuted))
            } else {
                let uuid = UUID()
                calls[id] = uuid
                let start = CXStartCallAction(call: uuid, handle: CXHandle(type: .generic, value: state.ongoingName))
                request(start)
                provider.reportCall(with: uuid, updated: update(name: state.ongoingName))
            }
        }
        let live = Set(state.rings.map(\.id)).union(state.ongoing.map { [$0] } ?? [])
        for (id, uuid) in calls where !live.contains(id) {
            provider.reportCall(with: uuid, endedAt: nil, reason: ringing.contains(id) ? .unanswered : .remoteEnded)
            forget(id)
        }
    }

    private func update(name: String) -> CXCallUpdate {
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: name)
        update.localizedCallerName = name
        update.hasVideo = false
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        return update
    }

    private func forget(_ id: String) {
        calls[id] = nil
        ringing.remove(id)
    }

    private func request(_ action: CXAction) {
        controller.request(CXTransaction(action: action)) { _ in }
    }

    private func id(of uuid: UUID) -> String? {
        calls.first { $0.value == uuid }?.key
    }
}

extension CallKitController: CXProviderDelegate {
    nonisolated func providerDidReset(_: CXProvider) {
        MainActor.assumeIsolated {
            calls = [:]
            ringing = []
            Task { await model?.leaveVoice() }
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        provider.reportOutgoingCall(with: action.callUUID, connectedAt: nil)
        action.fulfill()
    }

    nonisolated func provider(_: CXProvider, perform action: CXAnswerCallAction) {
        let uuid = action.callUUID
        action.fulfill()
        MainActor.assumeIsolated {
            guard let id = id(of: uuid) else { return }
            ringing.remove(id)
            // The call is answered in the app already when the system is only catching up.
            guard model?.activeVoiceChannel?.id.description != id,
                  let call = model?.incomingPrivateCalls.first(where: { $0.channelID.description == id }) else { return }
            Task { await model?.acceptPrivateCall(call) }
        }
    }

    nonisolated func provider(_: CXProvider, perform action: CXEndCallAction) {
        let uuid = action.callUUID
        action.fulfill()
        MainActor.assumeIsolated {
            guard let id = id(of: uuid) else { return }
            let wasRinging = ringing.contains(id)
            forget(id)
            if wasRinging, let call = model?.incomingPrivateCalls.first(where: { $0.channelID.description == id }) {
                Task { await model?.declinePrivateCall(call) }
            } else if model?.activeVoiceChannel?.id.description == id {
                Task { await model?.leaveVoice() }
            }
        }
    }

    nonisolated func provider(_: CXProvider, perform action: CXSetMutedCallAction) {
        let muted = action.isMuted
        action.fulfill()
        MainActor.assumeIsolated {
            guard let model, model.isVoiceMuted != muted else { return }
            Task { await model.toggleVoiceMute() }
        }
    }
}
