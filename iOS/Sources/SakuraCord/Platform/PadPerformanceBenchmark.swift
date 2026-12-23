#if DEBUG
import AppKitShim
import DiscordProtocol
@testable import SakuraCordCore
import SakuraCordModels

/// Runs the offline benchmarks on iPhone, against the fixture provider only. See `iOS/tools/benchmark.sh`.
@MainActor
enum PadPerformanceBenchmark {
    private static var provider: MockChatProvider?
    private static let timeline = ChannelID(rawValue: 210)
    private static let arguments = ProcessInfo.processInfo.arguments

    static func makeProvider(_ configuration: AppLaunchConfiguration) -> MockChatProvider {
        let provider = MockChatProvider(
            serverList: configuration.mockServerList,
            timelineMessageCount: configuration.includesChatPerformanceFixture ? 5_000 : nil,
            timelineIncludesAnimatedMedia: configuration.includesChatMediaPerformanceFixture,
            timelineIncludesVoiceMessages: configuration.includesChatVoicePerformanceFixture,
            timelineIncludesFiles: configuration.includesChatFilesPerformanceFixture,
            friendCount: configuration.runsFriendsPerformanceBenchmark ? 1_000 : nil
        )
        self.provider = provider
        return provider
    }

    static func run(model: AppModel) async {
        guard let provider else { return }
        let configuration = AppLaunchConfiguration(arguments: arguments)
        if configuration.runsChannelOpenBenchmark {
            await ChannelOpenBenchmark.run(model: model, channelID: timeline)
        } else if configuration.runsUnreadChurnBenchmark {
            await UnreadChurnBenchmark.run(model: model, provider: provider)
        } else if configuration.runsFriendsPerformanceBenchmark {
            await FriendsPerformanceBenchmark.run(model: model, provider: provider)
        } else if arguments.contains("--offline-navigation-churn") {
            await navigationChurn(model: model)
        } else if arguments.contains("--offline-reconnect-churn") {
            await reconnectChurn(model: model, provider: provider)
        } else if configuration.includesChatPerformanceFixture {
            model.selectedChannelID = timeline
            guard configuration.runsChatLiveArrivalStress else { return }
            await NativeTimelinePerformanceBenchmarkGate.shared.waitUntilStarted()
            await sendLiveMessages(model: model, provider: provider)
        }
    }

    /// 125 messages a second, of which the user sends one every two seconds. `emitTimelineStressMessages` has the user
    /// send every few messages, and each of those lays out the whole conversation again.
    private static func sendLiveMessages(model: AppModel, provider: MockChatProvider) async {
        guard let user = model.currentUser,
              let channel = model.snapshot?.channels.first(where: { $0.id == timeline }),
              let other = model.snapshot?.members.first(where: { $0.user.id != user.id })?.user
        else { return }
        for index in 0 ..< 2_400 {
            await provider.emit(.messageCreated(Message(
                id: MessageID(rawValue: 9_000_000_000 + UInt64(index)), channelID: timeline,
                author: index % 250 == 125 ? user : other,
                content: index.isMultiple(of: 3) ? "Live message \(index)\nwith a second line" : "Live message \(index)",
                timestamp: .now, guildID: channel.guildID
            )))
            if index % 4 == 3 { try? await Task.sleep(for: .milliseconds(32)) }
        }
    }

    private struct Round: Codable {
        var latencyMS: FriendsPerformanceBenchmark.Summary?
        var mainThreadCPUMS: Double
        var wallMS: Double
        var footprintMB: Double
    }

    /// Visits every text channel of every server. Later rounds revisit them all, so memory that keeps growing is a leak.
    private static func navigationChurn(model: AppModel) async {
        let channels = (model.snapshot?.channels ?? []).filter { $0.guildID != nil && $0.kind == .text && !model.hiddenChannelIDs.contains($0.id) }
        var rounds: [Round] = []
        for _ in 0 ..< 6 {
            rounds.append(await measureRound {
                var latencies: [Double] = []
                for channel in channels where channel.id != model.selectedChannelID {
                    let start = ProcessInfo.processInfo.systemUptime
                    model.navigate(to: channel.guildID, linkedChannelID: channel.id)
                    while model.selectedChannelID != channel.id { try? await Task.sleep(for: .milliseconds(1)) }
                    await AppPerformanceSignposts.waitForConversationFirstFrame(channelID: channel.id)
                    latencies.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
                    try? await Task.sleep(for: .milliseconds(100))
                }
                return latencies
            })
        }
        // Faster than any channel can finish loading, as when flicking down the list.
        rounds.append(await measureRound {
            for index in 0 ..< 200 {
                let channel = channels[index % channels.count]
                model.navigate(to: channel.guildID, linkedChannelID: channel.id)
                try? await Task.sleep(for: .milliseconds(30))
            }
            return []
        })
        write(rounds)
    }

    /// What the app does each time the socket drops and a new session's state arrives. No socket is opened.
    private static func reconnectChurn(model: AppModel, provider: MockChatProvider) async {
        guard let snapshot = model.snapshot else { return }
        var rounds: [Round] = []
        for _ in 0 ..< 5 {
            rounds.append(await measureRound {
                for _ in 0 ..< 10 {
                    for state: ConnectionState in [.backingOff, .connecting, .ready] {
                        await provider.emit(.connectionChanged(state))
                    }
                    await provider.emit(.snapshotChanged(snapshot))
                    try? await Task.sleep(for: .milliseconds(200))
                }
                return []
            })
        }
        write(rounds)
    }

    private static func measureRound(_ body: () async -> [Double]) async -> Round {
        let start = ProcessInfo.processInfo.systemUptime
        let cpu = NativeTimelineBenchmarkArtifact.currentThreadCPUTime()
        let latencies = await body()
        let usedCPU = NativeTimelineBenchmarkArtifact.currentThreadCPUTime() - cpu
        let wall = ProcessInfo.processInfo.systemUptime - start
        try? await Task.sleep(for: .seconds(1))
        return Round(
            latencyMS: .init(latencies), mainThreadCPUMS: usedCPU * 1_000, wallMS: wall * 1_000,
            footprintMB: Double(footprint()) / 1_048_576
        )
    }

    private static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return info.phys_footprint
    }

    private static func write(_ rounds: [Round]) {
        guard let path = ProcessInfo.processInfo.environment["SAKURACORD_PERFORMANCE_RESULT_PATH"] else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(rounds).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
#endif
