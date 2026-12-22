import DiscordProtocol
import Foundation
import Observation
@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// One server being set up, kept outside the sheet so its answers survive the sheet hiding for a security check.
@Observable
final class PadServerCreation {
    enum Kind { case friends, community }
    enum Step: Hashable { case template, details, access, community, review }

    var path: [Step] = []
    /// `nil` when the person skipped the question or started from a template.
    var kind: Kind?
    var template: ServerTemplate?
    var name = ""
    var description = ""
    var icon: ProfileImageUpload?
    var enablesCommunity = true
    var community = ServerCommunitySetup()
    /// One rule a line.
    var rulesText = ""

    private(set) var isCreating = false
    var error: String?
    /// Set once the server exists but something is left for the person to finish.
    private(set) var notice: String?
    @ObservationIgnored private var createdID: GuildID?

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var hasValidName: Bool { ServerCreationDraft.nameLength.contains(trimmedName.utf16.count) }

    var rules: [String] {
        rulesText.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var rulesProblem: String? {
        let rules = rules
        if rules.count > ServerCommunitySetup.maximumRuleCount {
            return "Use at most \(ServerCommunitySetup.maximumRuleCount) rules."
        }
        if rules.contains(where: { $0.utf16.count > ServerCommunitySetup.maximumRuleLength }) {
            return "Keep each rule to \(ServerCommunitySetup.maximumRuleLength) characters."
        }
        if rules.joined(separator: "\n").utf16.count > ServerCommunitySetup.maximumRulesLength {
            return "Keep all the rules together to \(ServerCommunitySetup.maximumRulesLength) characters."
        }
        return nil
    }

    var hasChanges: Bool {
        !name.isEmpty || !description.isEmpty || icon != nil || !rulesText.isEmpty || !community.welcomeMessage.isEmpty
    }

    var draft: ServerCreationDraft {
        var setup: ServerCommunitySetup?
        if kind == .community, enablesCommunity {
            setup = community
            setup?.rules = rules
            setup?.welcomeMessage = community.welcomeMessage.trimmingCharacters(in: .whitespacesAndNewlines)
            setup?.screensMembers = community.screensMembers && !rules.isEmpty
        }
        return ServerCreationDraft(
            name: trimmedName, description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: icon, templateCode: template?.code, community: setup
        )
    }

    func start(_ kind: Kind?) {
        self.kind = kind
        template = nil
        path = [.details]
    }

    /// Goes back to a page from the review.
    func edit(_ step: Step) {
        guard let index = path.firstIndex(of: step) else { return }
        path.removeSubrange((index + 1)...)
    }

    /// `finish` receives the new server, or `nil` when it hasn't reached the server list.
    func create(in model: AppModel, finish: @escaping (GuildID?) -> Void) {
        guard !isCreating, createdID == nil, hasValidName else { return }
        isCreating = true
        error = nil
        let draft = draft
        model.startAccountChildTask(account: model.accountSession()) { model, account in
            defer { self.isCreating = false }
            do {
                let id = try await account.provider.createServer(draft)
                self.createdID = id
                guard try await model.awaitJoinedGuild(id, account: account) != nil else { return }
                let unfinished = await account.provider.finishServerSetup(draft, in: id)
                guard model.isCurrentAccountSession(account) else { return }
                if unfinished.isEmpty {
                    finish(id)
                } else {
                    let parts = unfinished.map(\.title).formatted(.list(type: .and))
                    self.notice = "Discord didn’t accept these settings: \(parts). You can finish them in Discord’s server settings."
                }
            } catch is CancellationError {
            } catch {
                guard model.isCurrentAccountSession(account) else { return }
                if self.createdID == nil {
                    self.error = error.localizedDescription
                } else {
                    self.createdID = nil
                    self.notice = "It hasn’t reached your server list yet, so its other settings weren’t applied. "
                        + "Reconnect and check the list instead of creating it again."
                }
            }
        }
    }

    func acknowledgeNotice(finish: (GuildID?) -> Void) {
        notice = nil
        finish(createdID)
    }
}

private extension ServerSetupStep {
    var title: String {
        switch self {
        case .description: "description"
        case .community: "Community features"
        case .rules: "rules message"
        case .announcements: "announcement channel"
        case .welcomeScreen: "welcome screen"
        case .screening: "membership screening"
        }
    }
}

/// Presents server creation over the server rail.
struct PadServerCreationHost: ViewModifier {
    let model: AppModel
    @Binding var creation: PadServerCreation?

    func body(content: Content) -> some View {
        content
            // A security check opens in the window beneath, so the sheet steps aside until it is answered.
            .sheet(isPresented: Binding(
                get: { creation != nil && model.captcha.challenge == nil },
                set: { if !$0, model.captcha.challenge == nil { creation = nil } }
            )) {
                if let creation {
                    PadServerCreationFlow(model: model, creation: creation) { guildID in
                        self.creation = nil
                        if let guildID { model.selectGuild(guildID) }
                    }
                }
            }
            .onChange(of: model.isSwitchingAccounts) { creation = nil }
    }
}
