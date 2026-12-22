import Intents
import SakuraCordModels
import SwiftUI
import UIKit

/// Sends for a Siri without Apple Intelligence, which shows its own message card through SiriKit and knows no App Schemas.
nonisolated final class SiriMessageHandler: NSObject, INSendMessageIntentHandling {
    /// Starts the session first, since Siri can launch the app with no window.
    private let model: @MainActor @Sendable () async -> AppModel

    init(model: @escaping @MainActor @Sendable () async -> AppModel) {
        self.model = model
    }

    func resolveRecipients(for intent: INSendMessageIntent) async -> [INSendMessageRecipientResolutionResult] {
        // A named group stands in for its people.
        if intent.speakableGroupName != nil { return [.notRequired()] }
        guard let recipients = intent.recipients, !recipients.isEmpty else { return [.needsValue()] }
        var results: [INSendMessageRecipientResolutionResult] = []
        for recipient in recipients {
            let matches = await Self.people(id: recipient.customIdentifier, name: recipient.displayName, model: model())
            let people = matches.map(\.inPerson)
            let result: INSendMessageRecipientResolutionResult = switch people.count {
            case 0: .unsupported(forReason: .noAccount)
            case 1: .success(with: people[0])
            default: .disambiguation(with: people)
            }
            results.append(result)
        }
        return results
    }

    func resolveSpeakableGroupName(for intent: INSendMessageIntent) async -> INSpeakableStringResolutionResult {
        guard let group = intent.speakableGroupName else { return .notRequired() }
        let names = await Self.groups(named: group.spokenPhrase, model: model()).map(\.name)
        let matches = names.map { INSpeakableString(spokenPhrase: $0) }
        return switch matches.count {
        case 0: .unsupported()
        case 1: .success(with: matches[0])
        default: .disambiguation(with: matches)
        }
    }

    func resolveContent(for intent: INSendMessageIntent) async -> INStringResolutionResult {
        guard let content = intent.content, !content.isEmpty else { return .needsValue() }
        return .success(with: content)
    }

    func resolveOutgoingMessageType(for intent: INSendMessageIntent) async -> INOutgoingMessageTypeResolutionResult {
        .success(with: .outgoingMessageText)
    }

    func handle(intent: INSendMessageIntent) async -> INSendMessageIntentResponse {
        let ids = intent.recipients?.compactMap(\.customIdentifier) ?? []
        let code = await Self.send(
            intent.content ?? "", peopleIDs: ids, group: intent.speakableGroupName?.spokenPhrase, model: model()
        )
        return INSendMessageIntentResponse(code: code, userActivity: nil)
    }

    struct Person: Sendable {
        let id: String
        let name: String
        let username: String
        let avatarURL: URL?

        var inPerson: INPerson {
            INPerson(
                personHandle: INPersonHandle(value: username, type: .unknown), nameComponents: nil, displayName: name,
                image: avatarURL.flatMap { INImage(url: $0) }, contactIdentifier: nil, customIdentifier: id
            )
        }
    }

    /// An exact name wins, so "Alex" does not ask about "Alexander" too.
    @MainActor private static func people(id: String?, name: String, model: AppModel) -> [Person] {
        let everyone = model.intentPeople()
        let known = everyone.filter { $0.id.description == id }
        let matches = known.isEmpty ? model.intentPeople(matching: name) : known
        let people = matches.map {
            Person(id: $0.id.description, name: model.friendNickname(for: $0.id) ?? $0.displayName, username: $0.username, avatarURL: $0.avatarURL)
        }
        let exact = people.filter { [$0.name, $0.username].contains { $0.localizedCaseInsensitiveCompare(name) == .orderedSame } }
        return exact.isEmpty ? people : exact
    }

    @MainActor private static func groups(named name: String, model: AppModel) -> [Channel] {
        let groups = model.snapshot?.channels.filter { $0.kind == .groupDirectMessage && $0.name.localizedStandardContains(name) } ?? []
        let exact = groups.filter { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        return exact.isEmpty ? groups : exact
    }

    @MainActor private static func send(
        _ text: String, peopleIDs: [String], group: String?, model: AppModel
    ) async -> INSendMessageIntentResponseCode {
        guard AppIntentsCapability.sendMessages.isAllowed else { return .failure }
        guard model.snapshot != nil else { return .failureRequiringAppLaunch }
        do {
            let channel: Channel
            if let group {
                // Two groups can share a name, and the wrong one must not get the message.
                let matches = groups(named: group, model: model)
                guard matches.count == 1 else { return .failureRequiringAppLaunch }
                channel = matches[0]
            } else {
                channel = try await model.intentChannel(peopleIDs: peopleIDs)
            }
            _ = try await model.intentSend(text, files: [], in: channel)
            return .success
        } catch {
            return .failure
        }
    }
}

/// Siri's messaging access. Apple gives it to paid developer accounts only, so an app signed with a free one never has it.
enum SiriAccess {
    /// Asking Siri anything without the entitlement crashes, so the signing profile is read first.
    static let isSigned: Bool = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let profile = try? Data(contentsOf: url)
        else { return false }
        return profile.range(of: Data("com.apple.developer.siri".utf8)) != nil
    }()

    static func request() async -> INSiriAuthorizationStatus {
        await withCheckedContinuation { continuation in
            INPreferences.requestSiriAuthorization { continuation.resume(returning: $0) }
        }
    }

    /// Lets Siri recognize Discord names that are not in Contacts.
    static func teach(_ conversations: [ConversationEntity]) {
        guard isSigned, INPreferences.siriAuthorizationStatus() == .authorized else { return }
        let people = conversations.flatMap(\.recipients).map(\.name)
        let groups = conversations.compactMap(\.conversationName)
        INVocabulary.shared().setVocabularyStrings(NSOrderedSet(array: people), of: .contactName)
        INVocabulary.shared().setVocabularyStrings(NSOrderedSet(array: groups), of: .contactGroupName)
    }
}

/// Turns on Siri's message card, or says why it can't be.
struct SiriAccessSection: View {
    let model: AppModel
    @State private var status = SiriAccess.isSigned ? INPreferences.siriAuthorizationStatus() : .restricted

    var body: some View {
        Section {
            if !SiriAccess.isSigned {
                Text("This copy of SakuraCord wasn’t signed with Siri access, which needs a paid Apple developer account.")
            } else if status == .authorized {
                Label("Siri can send your messages", systemImage: "checkmark.circle.fill")
            } else if status == .notDetermined {
                Button("Allow Siri to Send Messages") {
                    Task {
                        status = await SiriAccess.request()
                        SiriAccess.teach(AppIntentsCapability.spotlight.isAllowed ? model.intentConversations(includesActivity: false) : [])
                    }
                }
            } else {
                Link("Turn On Siri in Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
            }
        } header: {
            Text("Siri’s Message Card")
        } footer: {
            Text("Shows who a message goes to and lets you change it before Siri sends it. iPhones with Apple Intelligence don’t need this.")
        }
    }
}

/// UIKit asks the app delegate, and nothing else, for SiriKit handlers.
final class SiriAppDelegate: NSObject, UIApplicationDelegate {
    static var model: (@MainActor @Sendable () async -> AppModel)?

    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        guard intent is INSendMessageIntent, let model = Self.model else { return nil }
        return SiriMessageHandler(model: model)
    }
}
