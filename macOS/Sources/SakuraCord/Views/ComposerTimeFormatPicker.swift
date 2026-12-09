import MessageRendering
import SwiftUI

/// The `@time` menu: each format, previewing the current time as it counts.
struct ComposerTimeFormatPicker: View {
    static let styles: [DiscordTimestampToken.Style] = [
        .shortDateMediumTime, .longDateShortTime, .fullDateShortTime, .relative,
    ]

    @State private var clock = RelativeTimestampDisplayClock()

    @Binding var seconds: Int64
    @State private var phrase = ""
    let selectedIndex: Int
    let cornerRadius: CGFloat
    let keyboardSelectionRevision: Int
    let select: (DiscordTimestampToken.Style) -> Void
    let highlight: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            TextField("Now, or “in 5 minutes”, “friday 5pm”", text: $phrase)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .onChange(of: phrase) { _, phrase in
                    let date = phrase.isEmpty ? Date.now : Self.date(from: phrase)
                    if let date { seconds = Int64(date.timeIntervalSince1970) }
                }
                .onSubmit { select(Self.styles[selectedIndex]) }
            optionPanel
        }
        .onAppear { clock.start() }
        .onDisappear { clock.stop() }
    }

    private var optionPanel: some View {
        ComposerOptionPanel(
            title: "Time formats",
            rows: Self.styles,
            selectedIndex: selectedIndex,
            cornerRadius: cornerRadius,
            keyboardSelectionRevision: keyboardSelectionRevision,
            select: select,
            highlight: highlight,
            accessibilityLabel: preview,
            label: { Text(preview($0)).foregroundStyle(.primary).lineLimit(1) }
        )
    }

    private static let relativeExpression = RegularExpressionFactory.make(
        "^in\\s+(\\d+)\\s*(s|sec|second|m|min|minute|h|hr|hour|d|day|w|wk|week|mo|month|y|yr|year)s?$",
        options: .caseInsensitive
    )
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

    /// "in 5 minutes" style offsets first, which the date detector doesn't read, then absolute phrases such as "friday 5pm".
    static func date(from phrase: String, now: Date = .now) -> Date? {
        let text = phrase.trimmingCharacters(in: .whitespaces)
        let range = NSRange(location: 0, length: (text as NSString).length)
        if let match = relativeExpression.firstMatch(in: text, range: range),
           let amount = Int((text as NSString).substring(with: match.range(at: 1))) {
            let unit = (text as NSString).substring(with: match.range(at: 2)).lowercased()
            let component: Calendar.Component = switch unit {
            case "s", "sec", "second": .second
            case "m", "min", "minute": .minute
            case "h", "hr", "hour": .hour
            case "d", "day": .day
            case "w", "wk", "week": .weekOfYear
            case "mo", "month": .month
            default: .year
            }
            return Calendar.current.date(byAdding: component, value: amount, to: now)
        }
        return detector?.firstMatch(in: text, range: range)?.date
    }

    private func preview(_ style: DiscordTimestampToken.Style) -> String {
        DiscordTimestampToken(seconds: seconds, style: style).formatted(relativeTo: clock.date)
    }
}
