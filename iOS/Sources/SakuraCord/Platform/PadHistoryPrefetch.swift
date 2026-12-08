import Foundation
import SakuraCordModels

/// Newest-page reads started while the channel list is open, so the first open of a
/// listed channel finds its history already in flight or done. Each read is the
/// channel's one cold page: opening consumes it instead of requesting again.
@MainActor
final class PadHistoryPrefetch {
    private struct Entry {
        let accountGeneration: UInt64
        let accountRevision: UInt64
        let startedAt: ContinuousClock.Instant
        let task: Task<MessagePage, any Error>
    }

    private static let layouts = NSMapTable<AppModel, PadHistoryPrefetch>.weakToStrongObjects()
    /// How many listed channels are read per opening of the list.
    private static let channelLimit = 4
    /// A page older than this may be missing messages the Gateway delivered since.
    private static let freshness = Duration.seconds(30)

    static func forModel(_ model: AppModel) -> PadHistoryPrefetch {
        if let existing = layouts.object(forKey: model) { return existing }
        let created = PadHistoryPrefetch()
        layouts.setObject(created, forKey: model)
        return created
    }

    private var entries: [ChannelID: Entry] = [:]

    func start(model: AppModel) {
        guard model.sessionState == .workspace else { return }
        let account = model.accountSession()
        entries = entries.filter {
            $0.value.accountGeneration == account.generation && $0.value.accountRevision == account.installedRevision
                && $0.value.startedAt.duration(to: .now) < Self.freshness
        }
        // The DM list is ordered by recency and pins, so its top rows are what gets opened.
        let listed = model.selectedGuildID == nil
            ? DirectMessageInboxPolicy.conversations(in: model.visibleChannels, pinnedChannelIDs: model.pinnedDirectMessageIDs)
            : model.visibleChannels
        let candidates = listed
            .filter { ($0.kind == .text || $0.kind == .announcement || $0.kind == .directMessage || $0.kind == .groupDirectMessage) && $0.id != model.selectedChannelID }
            .lazy
            .filter { model.messageCache[$0.id] == nil && self.entries[$0.id] == nil }
            .prefix(Self.channelLimit)
        for channel in candidates {
            entries[channel.id] = Entry(
                accountGeneration: account.generation,
                accountRevision: account.installedRevision,
                startedAt: .now,
                task: model.makeHistoryRequestTask(channelID: channel.id, account: account)
            )
        }
    }

    /// Hands the read to the load that opens the channel, if it is still current.
    func take(_ channelID: ChannelID, account: AppModelAccountSession) -> Task<MessagePage, any Error>? {
        guard let entry = entries.removeValue(forKey: channelID),
              entry.accountGeneration == account.generation,
              entry.accountRevision == account.installedRevision,
              entry.startedAt.duration(to: .now) < Self.freshness
        else { return nil }
        return entry.task
    }
}

extension AppModel {
    func padTakePrefetchedHistory(for channelID: ChannelID, account: AppModelAccountSession) -> Task<MessagePage, any Error>? {
        PadHistoryPrefetch.forModel(self).take(channelID, account: account)
    }
}
