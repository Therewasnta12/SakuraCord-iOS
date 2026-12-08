import SakuraCordModels

extension AppModel {
    /// Pins or unpins a server channel at the top of its list, as the official client does.
    func togglePinnedChannel(_ channelID: ChannelID) {
        guard let channel = snapshot?.channels.first(where: { $0.id == channelID }),
              let guildID = channel.guildID,
              channelNotificationMutationTasks[channelID] == nil else { return }

        let currentOverride = channelNotificationOverride(for: channel) ?? ChannelNotificationOverride(channelID: channelID)
        let isPinned = !currentOverride.isPinnedChannel
        let flags = currentOverride.flags(settingPinnedChannel: isPinned)
        let generation = channelNotificationMutationGeneration
        let session = accountSession()
        let activeProvider = session.provider
        // Shown at once; Discord's USER_GUILD_SETTINGS_UPDATE confirms it.
        updateLocalChannelNotificationOverride(channel: channel) { $0.flags = flags }
        channelNotificationMutationTasks[channelID] = Task { [weak self] in
            do {
                try await activeProvider.updateGuildChannelPin(guildID: guildID, channelID: channelID, flags: flags)
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.isCurrentAccountSession(session),
                      generation == self.channelNotificationMutationGeneration else { return }
                self.updateLocalChannelNotificationOverride(channel: channel) { $0.flags = currentOverride.flags }
                self.errorMessage = "Discord did not accept the channel pin."
            }
            guard let self, self.isCurrentAccountSession(session),
                  generation == self.channelNotificationMutationGeneration else { return }
            self.channelNotificationMutationTasks[channelID] = nil
        }
    }
}
