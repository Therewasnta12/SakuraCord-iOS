@testable import SakuraCordCore
import AppIntents
import SakuraCordModels

@AppEntity(schema: .phone.phonePerson)
struct PhonePersonEntity {
    static let defaultQuery = PhonePersonQuery()

    /// The Discord user ID.
    let id: String
    var person: IntentPerson

    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ user: User, nickname: String?) {
        id = user.id.description
        name = nickname ?? user.displayName
        person = IntentPerson(user, nickname: nickname)
    }
}

struct PhonePersonQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    @MainActor func entities(for identifiers: [String]) async throws -> [PhonePersonEntity] {
        let wanted = Set(identifiers)
        return model.intentPhonePeople().filter { wanted.contains($0.id) }
    }

    @MainActor func entities(matching string: String) async throws -> [PhonePersonEntity] {
        let matches = Set(model.intentPeople(matching: string).map(\.id.description))
        return model.intentPhonePeople().filter { matches.contains($0.id) }
    }

    @MainActor func suggestedEntities() async throws -> [PhonePersonEntity] {
        model.intentPhonePeople()
    }
}

@AppEnum(schema: .phone.audioVisualMode)
enum CallMode: String {
    case audio, video

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.audio: "Audio", .video: "Video"]
}

@UnionValue
enum CallDestination {
    case person(PhonePersonEntity)
    case people([PhonePersonEntity])
}

/// "Call Alex": rings a friend or an existing group DM. `JoinCallIntent` is the one for voice channels.
@AppIntent(schema: .phone.startCall)
struct StartCallIntent {
    static let title: LocalizedStringResource = "Start Call"
    static let description = IntentDescription("Calls a friend, or a group DM you are already in.")
    static let supportedModes: IntentModes = .foreground

    var destination: CallDestination
    var audioVisualMode: CallMode
    @Dependency private var model: AppModel

    @MainActor func perform() async throws -> some IntentResult {
        try AppIntentsCapability.calls.check()
        let people = switch destination {
        case let .person(person): [person]
        case let .people(people): people
        }
        let channel = try await model.intentChannel(peopleIDs: people.map(\.id))
        // Siri can mishear a name, and starting a call rings the other person at once.
        try await requestConfirmation(actionName: .call, dialog: "Call \(channel.name)?")
        try await model.intentCall(channel, withVideo: audioVisualMode == .video)
        return .result()
    }
}

extension AppModel {
    func intentPhonePeople() -> [PhonePersonEntity] {
        intentPeople().map { PhonePersonEntity($0, nickname: friendNickname(for: $0.id)) }
    }

    func intentCall(_ channel: Channel, withVideo: Bool = false) async throws {
        guard canJoinVoice(channel) else { throw SakuraCordIntentError("You can’t call in \(channel.name).") }
        // The model reports a failed or declined join through state, not a thrown error.
        voiceErrorMessage = nil
        if channel.kind == .voice {
            await joinVoice(channel)
        } else {
            // Joins the call instead when one is already ringing there.
            await startPrivateCall(in: channel, withVideo: withVideo)
        }
        guard activeVoiceChannel?.id == channel.id, voiceErrorMessage == nil else {
            throw SakuraCordIntentError("\(voiceErrorMessage ?? String(localized: "Couldn’t join the call in \(channel.name)."))")
        }
    }
}
