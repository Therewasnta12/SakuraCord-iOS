import Foundation
import SakuraCordModels
import Testing
@testable import DiscordProtocol

/// A write replaces the whole top-level message, so a dropped sibling field
/// would reset another of the account's settings.
@Test func spamFilterWriteKeepsOtherTextSettings() {
    let sibling = DiscordSettingsProto.protoVarintField(5, 1)
    let root = DiscordSettingsProto.protoLengthDelimitedField(
        6, sibling + DiscordSettingsProto.protoVarintField(27, 2)
    )
    #expect(DiscordSettingsProto.spamFilter(in: root) == .nonFriends)

    let patch = DiscordSettingsProto.updatingSpamFilter(.all, in: root)
    #expect(patch == DiscordSettingsProto.protoLengthDelimitedField(
        6, sibling + DiscordSettingsProto.protoVarintField(27, 3)
    ))
}

@Test func activitySharingWriteKeepsStatusAndReadsBack() {
    let status = DiscordSettingsProto.protoLengthDelimitedField(1, Data([10, 3, 100, 110, 100]))
    #expect(DiscordSettingsProto.showsCurrentGame(in: status))

    let patch = DiscordSettingsProto.updatingShowsCurrentGame(false, in: status)
    let saved = DiscordSettingsProto.statusSettings(in: patch) ?? Data()
    #expect(!DiscordSettingsProto.showsCurrentGame(in: saved))
    #expect(saved.starts(with: status))
}
