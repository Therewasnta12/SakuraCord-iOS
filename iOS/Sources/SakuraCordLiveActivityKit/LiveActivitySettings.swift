import Foundation

/// The App Group the app and its Live Activities widget share files and settings through.
public enum LiveActivityAppGroup {
    /// Sideloaders such as Impactor re-sign with a group of their own, so the name comes from the
    /// profile this bundle was signed with; the build-time name applies when there is none.
    public static let identifier: String = {
        let fallback = "group.dev.sakuracord.SakuraCordPad"
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)),
              let profile = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound ..< end.upperBound], options: [], format: nil
              ) as? [String: Any],
              let groups = (profile["Entitlements"] as? [String: Any])?["com.apple.security.application-groups"] as? [String]
        else { return fallback }
        return groups.first ?? fallback
    }()
    public static var defaults: UserDefaults { UserDefaults(suiteName: identifier) ?? .standard }
    public static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            ?? FileManager.default.temporaryDirectory
    }
}

public struct LiveActivitySettings: Codable, Equatable, Sendable {
    /// The master switch; when off, no activity of any kind is started and the running ones end.
    public var liveActivitiesEnabled = true
    public var ongoingCallEnabled = true
    public var incomingCallEnabled = true
    public var scheduledEventsEnabled = true
    /// Guild IDs, highest priority first. Calls always outrank events; this ranks the servers' events.
    public var serverOrder: [String] = []
    public var servers: [String: ServerEventPrefs] = [:]

    public init() {}

    // Settings saved before the master switch existed have no key for it, and must not reset on that account.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        liveActivitiesEnabled = try values.decodeIfPresent(Bool.self, forKey: .liveActivitiesEnabled) ?? true
        ongoingCallEnabled = try values.decode(Bool.self, forKey: .ongoingCallEnabled)
        incomingCallEnabled = try values.decode(Bool.self, forKey: .incomingCallEnabled)
        scheduledEventsEnabled = try values.decode(Bool.self, forKey: .scheduledEventsEnabled)
        serverOrder = try values.decode([String].self, forKey: .serverOrder)
        servers = try values.decode([String: ServerEventPrefs].self, forKey: .servers)
    }

    /// Every server's events show until the server is turned off.
    public func prefs(for guildID: String) -> ServerEventPrefs { servers[guildID] ?? ServerEventPrefs() }
}

public struct ServerEventPrefs: Codable, Equatable, Sendable {
    public var enabled = true
    public var leadTime = LeadTime.thirtyMinutes

    public init(enabled: Bool = true, leadTime: LeadTime = .thirtyMinutes) {
        self.enabled = enabled
        self.leadTime = leadTime
    }
}

/// How long before an event its activity appears. A Live Activity lives at most 8 hours, so 6 hours is the longest.
public enum LeadTime: Int, Codable, CaseIterable, Sendable {
    case fiveMinutes = 300, fifteenMinutes = 900, thirtyMinutes = 1800
    case oneHour = 3600, threeHours = 10800, sixHours = 21600

    public var label: String {
        switch self {
        case .fiveMinutes: "5 min"
        case .fifteenMinutes: "15 min"
        case .thirtyMinutes: "30 min"
        case .oneHour: "1 hour"
        case .threeHours: "3 hours"
        case .sixHours: "6 hours"
        }
    }

    public var interval: TimeInterval { TimeInterval(rawValue) }

    /// When an event starting at `start` should begin showing.
    public func showAt(for start: Date) -> Date { start.addingTimeInterval(-interval) }

    /// Whether `now` falls in the event's window: from `showAt` up to, but not including, the start.
    public func isInWindow(start: Date, now: Date) -> Bool { now >= showAt(for: start) && now < start }
}
