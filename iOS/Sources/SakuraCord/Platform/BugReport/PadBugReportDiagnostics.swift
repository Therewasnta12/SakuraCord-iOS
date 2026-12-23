import Foundation
import MetricKit
import OSLog
@testable import SakuraCordCore
import UIKit

enum PadBugReportDiagnostics {
    private nonisolated static let limit = 30000

    static func collect(screen: String) async -> String {
        let device = UIDevice.current
        let monitored = device.isBatteryMonitoringEnabled
        device.isBatteryMonitoringEnabled = true
        let battery = device.batteryLevel < 0 ? "unknown" : device.batteryLevel.formatted(.percent.precision(.fractionLength(0)))
        device.isBatteryMonitoringEnabled = monitored
        // Read here: the release helpers belong to the main actor.
        let release = PadRelease.installedTag.map(PadRelease.versionName)
        return await report(screen: screen, system: "iOS \(device.systemVersion)", battery: battery, release: release)
    }

    @concurrent
    private nonisolated static func report(screen: String, system: String, battery: String, release: String?) async -> String {
        let process = ProcessInfo.processInfo
        let info = Bundle.main.infoDictionary
        let free = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        let thermal = switch process.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
        var text = """
        Model: \(model)
        System: \(system)
        App: \(release ?? info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] ?? "?"))
        Language: \(Locale.preferredLanguages.first ?? "?"), region: \(Locale.current.region?.identifier ?? "?")
        Free storage: \(free.map { $0.formatted(.byteCount(style: .file)) } ?? "unknown")
        Total memory: \(Int64(process.physicalMemory).formatted(.byteCount(style: .memory)))
        Low Power Mode: \(process.isLowPowerModeEnabled ? "on" : "off")
        Thermal state: \(thermal)
        Battery: \(battery)
        Screen: \(screen)
        Last crash or hang: \(PadBugReportScrubber.scrub(lastDiagnostic ?? "none recorded"))

        Log:
        """
        // Newest lines win the space that is left; the limit counts UTF-16 units, as the server does.
        var room = limit - text.utf16.count
        var lines: [String] = []
        for line in logLines().reversed() {
            room -= line.utf16.count + 1
            if room < 0 { break }
            lines.append(line)
        }
        for line in lines.reversed() { text += "\n" + line }
        return text
    }

    private nonisolated static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private nonisolated static var lastDiagnostic: String? {
        let payloads = MXMetricManager.shared.pastDiagnosticPayloads.sorted { $0.timeStampEnd > $1.timeStampEnd }
        for payload in payloads {
            let date = payload.timeStampEnd.formatted(.iso8601)
            if let crash = payload.crashDiagnostics?.last {
                return "\(CrashReport(crash, crashedAt: payload.timeStampEnd).title) (\(date))"
            }
            if let hang = payload.hangDiagnostics?.last {
                let frame = CrashReport.crashingFrame(in: hang.callStackTree.jsonRepresentation())
                return "Hang: \(hang.hangDuration.formatted())\(frame.map { " in \($0)" } ?? "") (\(date))"
            }
        }
        return nil
    }

    private nonisolated static func logLines() -> [String] {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let entries = try store.getEntries(matching: NSPredicate(format: "subsystem BEGINSWITH %@", "dev.sakuracord"))
            let time = Date.FormatStyle.dateTime.hour().minute().second()
            return entries.compactMap { $0 as? OSLogEntryLog }.suffix(200).map {
                "\($0.date.formatted(time)) [\($0.category)] \(PadBugReportScrubber.scrub($0.composedMessage))"
            }
        } catch {
            return ["Log unavailable: \(PadBugReportScrubber.scrub(error.localizedDescription))"]
        }
    }
}
