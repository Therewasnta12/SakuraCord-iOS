import Foundation

nonisolated enum InterfaceTypographyMetrics {
    static let messageTextSizeKey = "messageTextSize"
    static let messageTextSizeRange: ClosedRange<Double> = 12...24
    static let defaultMessageTextSize = 15.0
    /// Read once per layout pass; a change reaches text laid out after it, and every message after a relaunch.
    static var messageTextSize: CGFloat {
        let stored = UserDefaults.standard.object(forKey: messageTextSizeKey) as? Double ?? defaultMessageTextSize
        return CGFloat(min(max(stored, messageTextSizeRange.lowerBound), messageTextSizeRange.upperBound))
    }
    static let interfaceTextSize: CGFloat = 13
}

/// How the replied-to message stays readable; exactly one style is always active.
nonisolated enum InterfaceReplyStyle: String, CaseIterable, Identifiable, Sendable {
    case glass
    case adaptive
    case shadow

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .glass: LocalizedStringResource("Glass bubble", bundle: #bundle)
        case .adaptive: LocalizedStringResource("Adaptive colors", bundle: #bundle)
        case .shadow: LocalizedStringResource("Shadow", bundle: #bundle)
        }
    }
}

nonisolated enum InterfaceTimestampFormat: String, CaseIterable, Identifiable, Sendable {
    case system
    case twelveHour
    case twentyFourHour

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .system: LocalizedStringResource("System", bundle: #bundle)
        case .twelveHour: LocalizedStringResource("12-hour", bundle: #bundle)
        case .twentyFourHour: LocalizedStringResource("24-hour", bundle: #bundle)
        }
    }
}

nonisolated struct InterfaceSettingsSnapshot: Equatable, Sendable {
    static let defaults = Self(timestampFormat: .system, includesTimestampSeconds: false)

    var timestampFormat: InterfaceTimestampFormat
    var includesTimestampSeconds: Bool
    var alwaysShowsTimestamps = false
    var replyStyle = InterfaceReplyStyle.glass
    var replyShadow = false
}

nonisolated enum InterfaceTimestampFormatter {
    static func messageText(
        for date: Date,
        now: Date = .now,
        format: InterfaceTimestampFormat,
        includesSeconds: Bool,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let time = text(
            for: date,
            format: format,
            includesSeconds: includesSeconds,
            locale: locale,
            timeZone: timeZone,
            calendar: calendar
        )
        var calendar = calendar
        calendar.timeZone = timeZone
        if calendar.isDate(date, inSameDayAs: now) {
            return time
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday)
        {
            return String(localized: "Yesterday at \(time)", bundle: #bundle, locale: locale)
        }
        let fullDate = Date.FormatStyle(
            date: .omitted,
            time: .omitted,
            locale: locale,
            calendar: calendar,
            timeZone: timeZone
        ).day(.twoDigits).month(.twoDigits).year().format(date)
        return "\(fullDate), \(time)"
    }

    static func text(
        for date: Date,
        format: InterfaceTimestampFormat,
        includesSeconds: Bool,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        switch format {
        case .system:
            var style = Date.FormatStyle(
                date: .omitted,
                time: includesSeconds ? .standard : .shortened,
                locale: locale,
                calendar: calendar,
                timeZone: timeZone
            )
            style.capitalizationContext = .unknown
            return style.format(date)
        case .twelveHour:
            return verbatim(
                date,
                clock: .twelveHour,
                includesSeconds: includesSeconds,
                locale: locale,
                timeZone: timeZone,
                calendar: calendar
            )
        case .twentyFourHour:
            return verbatim(
                date,
                clock: .twentyFourHour,
                includesSeconds: includesSeconds,
                locale: locale,
                timeZone: timeZone,
                calendar: calendar
            )
        }
    }

    private static func verbatim(
        _ date: Date,
        clock: Date.FormatStyle.Symbol.VerbatimHour.Clock,
        includesSeconds: Bool,
        locale: Locale,
        timeZone: TimeZone,
        calendar: Calendar
    ) -> String {
        let hour: Date.FormatStyle.Symbol.VerbatimHour = .defaultDigits(
            clock: clock,
            hourCycle: clock == .twelveHour ? .oneBased : .zeroBased
        )
        let format: Date.FormatString
        if clock == .twelveHour {
            format = includesSeconds
                ? "\(hour: hour):\(minute: .twoDigits):\(second: .twoDigits) \(dayPeriod: .standard(.abbreviated))"
                : "\(hour: hour):\(minute: .twoDigits) \(dayPeriod: .standard(.abbreviated))"
        } else {
            format = includesSeconds
                ? "\(hour: hour):\(minute: .twoDigits):\(second: .twoDigits)"
                : "\(hour: hour):\(minute: .twoDigits)"
        }
        return Date.VerbatimFormatStyle(
            format: format,
            locale: locale,
            timeZone: timeZone,
            calendar: calendar
        ).format(date)
    }
}

@MainActor
final class InterfaceSettingsStore {
    static let shared = InterfaceSettingsStore()

    private let preferences: SettingsPreferenceStore

    init(preferences: SettingsPreferenceStore = .shared) {
        self.preferences = preferences
    }

    func load() -> InterfaceSettingsSnapshot {
        var value = InterfaceSettingsSnapshot.defaults
        value.timestampFormat = enumValue(.timestampFormat) ?? value.timestampFormat
        value.includesTimestampSeconds = boolValue(.timestampSeconds)
            ?? value.includesTimestampSeconds
        value.alwaysShowsTimestamps = boolValue(.alwaysShowTimestamps) ?? false
        value.replyStyle = enumValue(.replyStyle) ?? value.replyStyle
        value.replyShadow = boolValue(.replyShadow) ?? false
        return value
    }

    func save(_ value: InterfaceSettingsSnapshot) {
        preferences.set(.string(value.timestampFormat.rawValue), for: .timestampFormat)
        preferences.set(.bool(value.includesTimestampSeconds), for: .timestampSeconds)
        preferences.set(.bool(value.alwaysShowsTimestamps), for: .alwaysShowTimestamps)
        preferences.set(.string(value.replyStyle.rawValue), for: .replyStyle)
        preferences.set(.bool(value.replyShadow), for: .replyShadow)
    }

    private func boolValue(_ id: SettingsControlID) -> Bool? {
        guard case let .bool(value) = preferences.value(for: id) else { return nil }
        return value
    }

    private func enumValue<Value: RawRepresentable>(
        _ id: SettingsControlID
    ) -> Value? where Value.RawValue == String {
        guard case let .string(value) = preferences.value(for: id) else { return nil }
        return Value(rawValue: value)
    }
}

@MainActor
extension AppModel {
    func applyInterfaceSettings(
        _ proposedValue: InterfaceSettingsSnapshot,
        persists: Bool = true
    ) {
        guard proposedValue != interfaceSettings else { return }
        interfaceSettings = proposedValue
        if persists {
            InterfaceSettingsStore.shared.save(proposedValue)
        }
        invalidateTimelinePresentation()
    }
}
