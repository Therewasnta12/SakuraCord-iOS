import AppIntents
import Foundation

/// What the Live Activity buttons drive. The app registers its call handling here;
/// `LiveActivityIntent`s run in the app's process, so the widget never needs it.
@MainActor
public protocol VoiceCallControlling: AnyObject {
    func toggleMute() async
    func toggleDeafen() async
    func toggleCamera() async
    func toggleSpeaker() async
    func toggleParticipants() async
    func leaveCall() async
    func acceptCall(id: String) async
    func declineCall(id: String) async
}

@MainActor
public enum LiveActivityIntentRouter {
    public static weak var controller: (any VoiceCallControlling)?
    /// Turns the pages of the event activity led by the given event.
    public static var turnEventPage: ((_ eventID: String, _ by: Int) -> Void)?
}

public struct TurnEventPageIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Show Another Event"
    public static let isDiscoverable = false
    @Parameter(title: "Event") public var eventID: String
    @Parameter(title: "Offset") public var offset: Int

    public init() {}
    public init(eventID: String, offset: Int) {
        self.eventID = eventID
        self.offset = offset
    }

    @MainActor public func perform() async throws -> some IntentResult {
        LiveActivityIntentRouter.turnEventPage?(eventID, offset)
        return .result()
    }
}

/// Lets the app and widget targets find the intents defined in this package.
public struct SakuraCordLiveActivityIntents: AppIntentsPackage {}

public struct ToggleMuteIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Toggle Mute"
    public static let isDiscoverable = false
    public init() {}

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.toggleMute()
        return .result()
    }
}

public struct ToggleDeafenIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Toggle Deafen"
    public static let isDiscoverable = false
    public init() {}

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.toggleDeafen()
        return .result()
    }
}

public struct ToggleCameraIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Toggle Camera"
    public static let isDiscoverable = false
    public init() {}

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.toggleCamera()
        return .result()
    }
}

public struct ToggleSpeakerIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Toggle Speaker"
    public static let isDiscoverable = false
    public init() {}

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.toggleSpeaker()
        return .result()
    }
}

public struct ToggleParticipantsIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Show Participants"
    public static let isDiscoverable = false
    public init() {}

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.toggleParticipants()
        return .result()
    }
}

public struct LeaveCallIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Leave Call"
    public static let isDiscoverable = false
    public init() {}

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.leaveCall()
        return .result()
    }
}

public struct AcceptCallIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Accept Call"
    public static let isDiscoverable = false
    @Parameter(title: "Call") public var callID: String

    public init() {}
    public init(callID: String) { self.callID = callID }

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.acceptCall(id: callID)
        return .result()
    }
}

public struct DeclineCallIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Decline Call"
    public static let isDiscoverable = false
    @Parameter(title: "Call") public var callID: String

    public init() {}
    public init(callID: String) { self.callID = callID }

    @MainActor public func perform() async throws -> some IntentResult {
        await LiveActivityIntentRouter.controller?.declineCall(id: callID)
        return .result()
    }
}
