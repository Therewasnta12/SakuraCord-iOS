import Foundation

/// What a person chose for a server they are about to create.
public struct ServerCreationDraft: Equatable, Sendable {
    public static let nameLength = 2 ... 100
    public static let maximumDescriptionLength = 300

    public var name: String
    public var description: String
    public var icon: ProfileImageUpload?
    public var templateCode: String?
    /// `nil` leaves Discord's Community features off.
    public var community: ServerCommunitySetup?

    public init(
        name: String, description: String = "", icon: ProfileImageUpload? = nil,
        templateCode: String? = nil, community: ServerCommunitySetup? = nil
    ) {
        self.name = name
        self.description = description
        self.icon = icon
        self.templateCode = templateCode
        self.community = community
    }
}

public struct ServerCommunitySetup: Equatable, Sendable {
    public static let maximumRuleCount = 16
    public static let maximumRuleLength = 300
    /// The rules are also posted as one message.
    public static let maximumRulesLength = 2000
    public static let maximumWelcomeMessageLength = 140

    public var verification: ServerVerificationLevel
    public var rules: [String]
    /// Empty leaves the welcome screen off.
    public var welcomeMessage: String
    public var createsAnnouncementChannel: Bool
    /// New members agree to `rules` before they can talk.
    public var screensMembers: Bool

    public init(
        verification: ServerVerificationLevel = .low, rules: [String] = [], welcomeMessage: String = "",
        createsAnnouncementChannel: Bool = true, screensMembers: Bool = false
    ) {
        self.verification = verification
        self.rules = rules
        self.welcomeMessage = welcomeMessage
        self.createsAnnouncementChannel = createsAnnouncementChannel
        self.screensMembers = screensMembers
    }
}

/// Discord requires at least `low` of a Community server.
public enum ServerVerificationLevel: Int, CaseIterable, Sendable {
    case low = 1, medium, high, highest
}

/// A part of the setup that follows creation, reported when Discord didn't accept it.
public enum ServerSetupStep: Sendable {
    case description, community, rules, announcements, welcomeScreen, screening
}

public struct ServerTemplate: Equatable, Sendable {
    public var code: String
    public var name: String
    public var description: String?
    public var channelNames: [String]

    public init(code: String, name: String, description: String?, channelNames: [String]) {
        self.code = code
        self.name = name
        self.description = description
        self.channelNames = channelNames
    }

    /// The code in a `discord.new` or `discord.com/template` link, or a bare code.
    public static func code(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let code = trimmed.split(separator: "/").last.map(String.init),
              code.wholeMatch(of: /[A-Za-z0-9]{2,32}/) != nil else { return nil }
        return code
    }
}
