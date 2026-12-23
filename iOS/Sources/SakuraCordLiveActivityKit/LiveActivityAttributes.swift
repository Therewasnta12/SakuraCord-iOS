import ActivityKit
import Foundation

/// Someone in the call, as the widget draws them. Widgets cannot load remote images and a free or
/// sideloaded account may have no App Group to share files through, so the avatar travels inside the
/// activity's own state, which ActivityKit caps at 4 KB.
public struct CallParticipant: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var avatar: Data?
    /// For the participant list, and the initials shown when the picture could not be saved.
    public var name: String?

    public init(id: String, avatar: Data?, name: String? = nil) {
        self.id = id
        self.avatar = avatar
        self.name = name
    }
}

public struct OngoingCallAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        /// At most five, the order they are drawn in.
        public var participants: [CallParticipant]
        public var speakingIDs: Set<String>
        public var isMuted: Bool
        public var isDeafened: Bool
        public var isCameraOn: Bool
        /// Whether sound plays through the loudspeaker rather than the earpiece or headphones.
        public var isSpeakerOn: Bool
        /// How loud your microphone is, `0...4`; the waveform in the island is drawn from it.
        public var inputLevel: Int
        /// Whether the activity lists everyone in the call, which makes it taller.
        public var showsParticipants: Bool

        public init(
            participants: [CallParticipant], speakingIDs: Set<String>,
            isMuted: Bool, isDeafened: Bool, isCameraOn: Bool, isSpeakerOn: Bool, inputLevel: Int = 0,
            showsParticipants: Bool = false
        ) {
            self.inputLevel = inputLevel
            self.showsParticipants = showsParticipants
            self.participants = participants
            self.speakingIDs = speakingIDs
            self.isMuted = isMuted
            self.isDeafened = isDeafened
            self.isCameraOn = isCameraOn
            self.isSpeakerOn = isSpeakerOn
        }

        // Activities started before `inputLevel` existed still decode.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            participants = try c.decode([CallParticipant].self, forKey: .participants)
            speakingIDs = try c.decode(Set<String>.self, forKey: .speakingIDs)
            isMuted = try c.decode(Bool.self, forKey: .isMuted)
            isDeafened = try c.decode(Bool.self, forKey: .isDeafened)
            isCameraOn = try c.decode(Bool.self, forKey: .isCameraOn)
            isSpeakerOn = try c.decode(Bool.self, forKey: .isSpeakerOn)
            inputLevel = try c.decodeIfPresent(Int.self, forKey: .inputLevel) ?? 0
            showsParticipants = try c.decodeIfPresent(Bool.self, forKey: .showsParticipants) ?? false
        }
    }

    /// The voice channel's ID; a Discord call has no other identity.
    public var callID: String
    public var guildID: String?
    public var channelName: String
    public var guildName: String?
    public var startedAt: Date

    public init(callID: String, guildID: String?, channelName: String, guildName: String?, startedAt: Date) {
        self.callID = callID
        self.guildID = guildID
        self.channelName = channelName
        self.guildName = guildName
        self.startedAt = startedAt
    }
}

public struct IncomingCallAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var isRinging: Bool
        public init(isRinging: Bool) { self.isRinging = isRinging }
    }

    /// The ringing private channel's ID.
    public var callID: String
    public var callerName: String
    public var callerAvatarFile: String?
    public var isVideo: Bool
    public var ringStartedAt: Date

    public init(callID: String, callerName: String, callerAvatarFile: String?, isVideo: Bool, ringStartedAt: Date) {
        self.callID = callID
        self.callerName = callerName
        self.callerAvatarFile = callerAvatarFile
        self.isVideo = isVideo
        self.ringStartedAt = ringStartedAt
    }
}

/// An event that starts together with the one the activity leads with, listed with it.
public struct EventSummary: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var guildName: String
    public var start: Date
    public var end: Date?
    public var status: EventStatus
    public var deepLink: URL

    public init(id: String, name: String, guildName: String, start: Date, end: Date?, status: EventStatus, deepLink: URL) {
        self.id = id
        self.name = name
        self.guildName = guildName
        self.start = start
        self.end = end
        self.status = status
        self.deepLink = deepLink
    }
}

public struct ScheduledEventAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var status: EventStatus
        public var others: [EventSummary]
        /// Discord's optional `scheduled_end_time`; state rather than attributes, so an edited end updates in place.
        public var endDate: Date?
        /// A tiny JPEG: a sideloaded free account has no App Group to share files through, and ActivityKit caps attributes plus state at 4 KB.
        /// State rather than attributes, so an icon that fails to load at the start still arrives.
        public var guildIcon: Data?
        public init(status: EventStatus, others: [EventSummary] = [], endDate: Date? = nil, guildIcon: Data? = nil) {
            self.status = status
            self.others = others
            self.endDate = endDate
            self.guildIcon = guildIcon
        }
    }

    public var eventID: String
    public var guildID: String
    public var guildName: String
    public var eventName: String
    /// Part of the attributes, so a moved event is ended and started again rather than updated.
    public var startDate: Date
    public var channelID: String?
    public var deepLink: URL

    public init(
        eventID: String, guildID: String, guildName: String,
        eventName: String, startDate: Date, channelID: String?, deepLink: URL
    ) {
        self.eventID = eventID
        self.guildID = guildID
        self.guildName = guildName
        self.eventName = eventName
        self.startDate = startDate
        self.channelID = channelID
        self.deepLink = deepLink
    }
}

public enum LiveActivityDeepLink {
    public static let scheme = "sakuracord"
    /// Takes the place of a channel ID to open the server's events.
    public static let eventsPath = "events"

    /// `sakuracord://channels/{guildID}/{channelID}`; the channel part is omitted for events outside a channel.
    public static func channel(guildID: String, channelID: String?) -> URL {
        var url = URL(string: "\(scheme)://channels/\(guildID)")!
        if let channelID { url.append(path: channelID) }
        return url
    }

    /// The guild and optional channel a link points at, or nil for any other URL.
    public static func parse(_ url: URL) -> (guildID: String, channelID: String?)? {
        guard url.scheme == scheme, url.host() == "channels" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let guildID = parts.first else { return nil }
        return (guildID, parts.dropFirst().first)
    }
}
