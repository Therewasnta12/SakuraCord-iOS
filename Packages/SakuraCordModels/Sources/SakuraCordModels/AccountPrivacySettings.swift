/// Which direct messages Discord screens for spam. Raw values are
/// `TextAndImagesSettings.DmSpamFilterV2`.
public enum DirectMessageSpamFilter: Int, Sendable, CaseIterable {
    case off = 1
    case nonFriends = 2
    case all = 3
}

/// Privacy settings stored on the Discord account.
public struct AccountPrivacySettings: Equatable, Sendable {
    public var sharesActivity: Bool
    public var spamFilter: DirectMessageSpamFilter

    public init(sharesActivity: Bool = true, spamFilter: DirectMessageSpamFilter = .nonFriends) {
        self.sharesActivity = sharesActivity
        self.spamFilter = spamFilter
    }
}
