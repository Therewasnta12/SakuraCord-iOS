@testable import SakuraCordCore
import CallKit
import Foundation

/// Shows the system incoming-call screen while a private call rings. Only the ring goes through
/// CallKit; once answered, the app's own voice stack owns the call.
@MainActor
final class CallKitManager: NSObject, CXProviderDelegate {
    static let shared = CallKitManager()

    var controller: AppModelCallController?
    private let provider: CXProvider
    private var current: (channelID: String, uuid: UUID)?

    private override init() {
        let configuration = CXProviderConfiguration()
        configuration.supportsVideo = false
        configuration.supportedHandleTypes = [.generic]
        configuration.maximumCallsPerCallGroup = 1
        provider = CXProvider(configuration: configuration)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    /// Follows the ringing call: nil when nothing rings.
    func ring(channelID: String?, callerName: String) {
        guard channelID != current?.channelID else { return }
        endCurrent()
        guard let channelID else { return }
        let uuid = UUID()
        current = (channelID, uuid)
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: callerName)
        update.localizedCallerName = callerName
        provider.reportNewIncomingCall(with: uuid, update: update) { _ in }
    }

    private func endCurrent() {
        guard let current else { return }
        provider.reportCall(with: current.uuid, endedAt: nil, reason: .remoteEnded)
        self.current = nil
    }

    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor in current = nil }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        action.fulfill()
        Task { @MainActor in
            guard let channelID = current?.channelID else { return }
            endCurrent()
            await controller?.acceptCall(id: channelID)
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        action.fulfill()
        Task { @MainActor in
            guard let channelID = current?.channelID else { return }
            current = nil
            await controller?.declineCall(id: channelID)
        }
    }
}
