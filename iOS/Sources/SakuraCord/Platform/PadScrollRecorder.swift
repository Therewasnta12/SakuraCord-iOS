import AppKit
import SakuraCordCore
import UIKit

/// Writes Documents/scroll-report.txt after each scroll: how many frames came late, and what the main thread was
/// running. Function names only. Diagnostic only, not for release.
final class PadScrollRecorder: NSObject {
    static let shared = PadScrollRecorder()
    private nonisolated static let file = URL.documentsDirectory.appending(path: "scroll-report.txt")

    private let sampler = PadMainThreadSampler()
    private var link: CADisplayLink?
    /// When each frame's callback ran, and how long the frame was meant to last.
    private var ticks: [(time: TimeInterval, duration: TimeInterval)] = []
    private var ending: Task<Void, Never>?

    func start() {
        try? FileManager.default.removeItem(at: Self.file)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(began), name: NSScrollView.willStartLiveScrollNotification, object: nil)
        center.addObserver(self, selector: #selector(ended), name: NSScrollView.didEndLiveScrollNotification, object: nil)
    }

    @objc private func began() {
        ending?.cancel()
        guard link == nil else { return }
        ticks = []
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
        sampler.start()
    }

    @objc private func ended() {
        ending?.cancel()
        // Flicks in a row make one recording.
        ending = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        ticks.append((ProcessInfo.processInfo.systemUptime, link.targetTimestamp - link.timestamp))
    }

    private func finish() {
        link?.invalidate()
        link = nil
        let samples = sampler.stop()
        let ticks = ticks
        Task.detached(priority: .utility) {
            let report = Self.report(samples: samples, ticks: ticks)
            guard let handle = try? FileHandle(forWritingTo: Self.file) else {
                try? report.write(to: Self.file, atomically: true, encoding: .utf8)
                return
            }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(report.utf8))
            try? handle.close()
        }
    }

    private nonisolated static func report(
        samples: [PadMainThreadSampler.Sample], ticks: [(time: TimeInterval, duration: TimeInterval)]
    ) -> String {
        let gaps = zip(ticks, ticks.dropFirst()).map { (start: $0.time, end: $1.time, expected: $0.duration) }
        let late = gaps.filter { $0.end - $0.start > max($0.expected, 1.0 / 120) * 1.5 }
        let lateSamples = samples.filter { sample in late.contains { $0.start <= sample.time && sample.time <= $0.end } }
        let length = (ticks.last?.time ?? 0) - (ticks.first?.time ?? 0)
        let worst = late.map { Int(($0.end - $0.start) * 1_000) }.sorted(by: >).prefix(12)
        var lines = [
            "=== scroll of \(String(format: "%.1f", length)) s, \(ticks.count) frames, \(late.count) late",
            "worst gaps ms: \(worst)",
            "samples \(samples.count), in late frames \(lateSamples.count)",
        ]
        for (title, set) in [("LATE", lateSamples), ("ALL", samples)] {
            var inclusive: [UInt: Int] = [:]
            for sample in set { for address in Set(sample.frames) { inclusive[address, default: 0] += 1 } }
            var byName: [String: Int] = [:]
            var stacks: [[UInt]: Int] = [:]
            for (address, count) in inclusive { byName[PadMainThreadSampler.name(address), default: 0] += count }
            for sample in set { stacks[Array(sample.frames.prefix(40)), default: 0] += 1 }
            lines.append("--- \(title) by function")
            lines += byName.sorted { $0.value > $1.value }.prefix(150).map { "\($0.value) \($0.key)" }
            lines.append("--- \(title) stacks")
            for (stack, count) in stacks.sorted(by: { $0.value > $1.value }).prefix(40) {
                lines.append("x\(count)")
                lines += stack.map { "    " + PadMainThreadSampler.name($0) }
            }
        }
        return lines.joined(separator: "\n") + "\n\n"
    }
}
