public extension ChannelNotificationOverride {
    /// Browse Channels' opt-in. Discord sets it with a pin and leaves it when unpinning.
    static let optInFlag: UInt64 = 1 << 12

    /// A server channel uses the same FAVORITED bit as a pinned DM.
    var isPinnedChannel: Bool { isPinnedDirectMessage }

    func flags(settingPinnedChannel isPinned: Bool) -> UInt64 {
        isPinned
            ? flags | Self.pinnedDirectMessageFlag | Self.optInFlag
            : flags & ~Self.pinnedDirectMessageFlag
    }
}
