import Foundation
import MetricKit

/// Crash diagnostics the system collected for SakuraCord, turned into reports
/// that carry only the crash's kind and its unsymbolicated call stacks.
nonisolated struct CrashReport: Equatable, Sendable {
    static let enabledKey = "autoReportCrashes"
    static let lastReportedAtKey = "autoReportCrashesLastReportedAt"

    let crashedAt: Date
    let title: String
    let summary: String
    let callStacks: Data

    /// Crashes the system recorded after `date`, oldest first.
    static func pending(since date: Date) -> [Self] {
        MXMetricManager.shared.pastDiagnosticPayloads
            .filter { $0.timeStampEnd > date }
            .sorted { $0.timeStampEnd < $1.timeStampEnd }
            .flatMap { payload in
                (payload.crashDiagnostics ?? []).map { Self($0, crashedAt: payload.timeStampEnd) }
            }
    }

    init(_ diagnostic: MXCrashDiagnostic, crashedAt: Date) {
        let callStacks = diagnostic.callStackTree.jsonRepresentation()
        let signal = diagnostic.signal.map { String(cString: strsignal($0.int32Value)) }
        let exception = diagnostic.exceptionType.map { Self.exceptionNames[$0.intValue] ?? "exception \($0)" }
        let frame = Self.crashingFrame(in: callStacks)
        self.crashedAt = crashedAt
        self.callStacks = callStacks
        title = String(["Crash:", exception ?? signal ?? "unknown", frame.map { "in \($0)" }]
            .compactMap(\.self).joined(separator: " ").prefix(IssueReportForm.titleLengthRange.upperBound))
        // The Objective-C exception's message is left out: it can quote app content.
        summary = [
            "SakuraCord crashed on \(crashedAt.formatted(.iso8601)) and reported it automatically.",
            exception.map { "Exception: \($0)" },
            signal.map { "Signal: \($0)" },
            diagnostic.exceptionReason.map { "Objective-C exception: \($0.exceptionName) (\($0.className))" },
            diagnostic.terminationReason.map { "Termination reason: \($0)" },
            frame.map { "Crashing frame: \($0)" },
            "The attached call stacks are unsymbolicated and contain no messages or account data."
        ].compactMap(\.self).joined(separator: "\n")
    }

    var upload: IssueReportUpload {
        IssueReportUpload(
            name: "SakuraCord-Crash-\(Int(crashedAt.timeIntervalSince1970)).json",
            contentType: "application/json",
            data: callStacks
        )
    }

    private static let exceptionNames = [
        1: "EXC_BAD_ACCESS", 2: "EXC_BAD_INSTRUCTION", 3: "EXC_ARITHMETIC", 4: "EXC_EMULATION",
        5: "EXC_SOFTWARE", 6: "EXC_BREAKPOINT", 10: "EXC_CRASH", 11: "EXC_RESOURCE", 12: "EXC_GUARD"
    ]

    private struct Tree: Decodable {
        struct Stack: Decodable {
            let threadAttributed: Bool?
            let callStackRootFrames: [Frame]
        }

        struct Frame: Decodable {
            let binaryName: String?
            let offsetIntoBinaryTextSegment: Int?
            let subFrames: [Frame]?
        }

        let callStacks: [Stack]
    }

    /// The innermost frame of the crashed thread inside SakuraCord's own binary.
    static func crashingFrame(in json: Data) -> String? {
        guard let tree = try? JSONDecoder().decode(Tree.self, from: json),
              let stack = tree.callStacks.first(where: { $0.threadAttributed == true })
        else { return nil }
        let executable = Bundle.main.executableURL?.lastPathComponent
        var frame = stack.callStackRootFrames.first
        while let current = frame, current.binaryName != executable {
            frame = current.subFrames?.first
        }
        guard let frame, let name = frame.binaryName, let offset = frame.offsetIntoBinaryTextSegment else { return nil }
        return "\(name) +0x\(String(offset, radix: 16))"
    }
}

/// Wakes the app model when the system delivers new diagnostics.
final class CrashDiagnosticsSubscriber: NSObject, MXMetricManagerSubscriber {
    private let onReceive: @MainActor () -> Void

    init(onReceive: @escaping @MainActor () -> Void) {
        self.onReceive = onReceive
        super.init()
        MXMetricManager.shared.add(self)
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard payloads.contains(where: { $0.crashDiagnostics?.isEmpty == false }) else { return }
        Task { @MainActor in onReceive() }
    }
}
