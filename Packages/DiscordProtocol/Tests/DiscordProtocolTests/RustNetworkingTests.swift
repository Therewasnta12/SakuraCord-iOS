import CGatewayReceiver
import Foundation
import SakuraCordModels
import Testing
@testable import DiscordProtocol

func messageJSON(_ i: Int) -> String {
    let id = 1_200_000_000_000_000_000 + i * 7_919_000_000
    var s = """
    {"id":"\(id)","type":0,"content":"message number \(i) with some text, a mention <@123456789012345678> and an emoji <:sakura:998877665544332211> plus unicode ✨🌸 日本語",
    "channel_id":"111111111111111111","author":{"id":"2222222222222222\(i % 90 + 10)","username":"user\(i % 17)","avatar":"a1b2c3d4e5f60718293a4b5c6d7e8f90","discriminator":"0","public_flags":64,"flags":64,"banner":null,"accent_color":null,"global_name":"User \(i % 17)","avatar_decoration_data":{"asset":"a_deadbeef","sku_id":"1144058844004233369","expires_at":null},"collectibles":null,"display_name_styles":null,"banner_color":null,"clan":{"identity_guild_id":"999","identity_enabled":true,"tag":"SKRA","badge":"abcdef"},"primary_guild":null},
    "attachments":[],"embeds":[],"mentions":[{"id":"123456789012345678","username":"someone","avatar":null,"discriminator":"0","public_flags":0,"flags":0,"global_name":"Someone","member":{"roles":["1","2","3"],"premium_since":null,"pending":false,"nick":null,"mute":false,"joined_at":"2023-01-02T03:04:05.678000+00:00","flags":0,"deaf":false,"communication_disabled_until":null,"avatar":null,"banner":null}}],
    "mention_roles":[],"pinned":false,"mention_everyone":false,"tts":false,"timestamp":"2026-12-0\(i % 9 + 1)T10:11:12.345000+00:00","edited_timestamp":null,"flags":0,"components":[],"reactions":[{"emoji":{"id":null,"name":"🌸"},"count":\(i % 5 + 1),"count_details":{"burst":0,"normal":\(i % 5 + 1)},"burst_colors":[],"me_burst":false,"burst_me":false,"me":false,"burst_count":0}]
    """
    if i % 4 == 0 {
        s += ",\"referenced_message\":null,\"message_reference\":{\"type\":0,\"channel_id\":\"111111111111111111\",\"message_id\":\"\(id - 1)\",\"guild_id\":\"222\"}"
    }
    if i % 3 == 0 {
        s = s.replacingOccurrences(of: "\"attachments\":[]", with: "\"attachments\":[{\"id\":\"\(id + 1)\",\"filename\":\"IMG_\(i).heic\",\"size\":1234567,\"url\":\"https://cdn.discordapp.com/attachments/1/2/IMG_\(i).heic?ex=abc&is=def&hm=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef&\",\"proxy_url\":\"https://media.discordapp.net/attachments/1/2/IMG_\(i).heic?ex=abc&is=def&hm=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef&\",\"width\":3024,\"height\":4032,\"content_type\":\"image/heic\",\"content_scan_version\":0,\"placeholder\":\"abcdefghijk=\",\"placeholder_version\":1}]")
    }
    if i % 5 == 0 {
        s = s.replacingOccurrences(of: "\"embeds\":[]", with: "\"embeds\":[{\"type\":\"rich\",\"url\":\"https://example.com/a\",\"title\":\"An embed title\",\"description\":\"Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore.\",\"color\":16711680,\"fields\":[{\"name\":\"a\",\"value\":\"b\",\"inline\":true},{\"name\":\"c\",\"value\":\"d\",\"inline\":false}],\"thumbnail\":{\"url\":\"https://example.com/t.png\",\"proxy_url\":\"https://images-ext-1.discordapp.net/external/abc/t.png\",\"width\":64,\"height\":64,\"flags\":0},\"content_scan_version\":0}]")
    }
    return s + "}"
}

func pageJSON(_ count: Int) -> Data {
    Data("[" .appending((0 ..< count).map(messageJSON).joined(separator: ",")).appending("]").utf8)
}

/// READY_SUPPLEMENTAL-ish: many guilds with channels, roles, emojis; stresses wide objects and long arrays.
func readyJSON(guilds: Int) -> Data {
    let guild = { (g: Int) in
        let channels = (0 ..< 40).map { "{\"id\":\"\(g * 1000 + $0)\",\"type\":0,\"name\":\"channel-\($0)\",\"position\":\($0),\"parent_id\":\"\(g)\",\"topic\":\"topic text here\",\"nsfw\":false,\"rate_limit_per_user\":0,\"permission_overwrites\":[{\"id\":\"1\",\"type\":0,\"allow\":\"1024\",\"deny\":\"0\"}],\"flags\":0,\"last_message_id\":\"1200000000000000000\"}" }.joined(separator: ",")
        let roles = (0 ..< 25).map { "{\"id\":\"\(g * 100 + $0)\",\"name\":\"role \($0)\",\"color\":\($0 * 1000),\"hoist\":false,\"position\":\($0),\"permissions\":\"1071698660929\",\"managed\":false,\"mentionable\":true,\"flags\":0,\"icon\":null,\"unicode_emoji\":null}" }.joined(separator: ",")
        let emojis = (0 ..< 30).map { "{\"id\":\"\(g * 10 + $0)\",\"name\":\"emoji_\($0)\",\"roles\":[],\"require_colons\":true,\"managed\":false,\"animated\":false,\"available\":true}" }.joined(separator: ",")
        return "{\"id\":\"\(g)\",\"name\":\"Guild \(g)\",\"icon\":\"abcdef\",\"owner_id\":\"5\",\"member_count\":1234,\"large\":true,\"premium_tier\":2,\"features\":[\"COMMUNITY\",\"NEWS\",\"THREADS_ENABLED\"],\"channels\":[\(channels)],\"roles\":[\(roles)],\"emojis\":[\(emojis)],\"threads\":[],\"stickers\":[],\"joined_at\":\"2023-01-02T03:04:05.678000+00:00\"}"
    }
    return Data("{\"op\":0,\"s\":1,\"t\":\"READY\",\"d\":{\"v\":9,\"session_id\":\"abc\",\"guilds\":[\((0 ..< guilds).map(guild).joined(separator: ","))]}}".utf8)
}

// MARK: - Parity: the Rust paths must produce exactly what the Swift ones do.

@Test func `rust flat decoder reads message history pages exactly like JSONDecoder`() throws {
    // The last element is missing its id, so both decoders must skip it the same way.
    var page = pageJSON(60)
    page.removeLast()
    page.append(Data(",{\"content\":\"no id\"}]".utf8))
    let expected = try JSONDecoder().decode(LossyList<MessageDTO>.self, from: page)
    let actual = try #require(try FlatBufferDecoder.decode(LossyList<MessageDTO>.self, json: page))
    #expect(actual.skippedCount == expected.skippedCount && actual.skippedCount == 1)
    #expect(actual.elements.count == expected.elements.count)
    #expect(actual.elements.map { try? $0.domain() } == expected.elements.map { try? $0.domain() })
}

@Test func `rust leaves payloads it cannot represent to the Swift decoders`() throws {
    // 2^53 + 1 is not a double, so Rust declines rather than round it.
    #expect(try FlatBufferDecoder.decode(JSONValue.self, json: Data("{\"permissions\":9007199254740993}".utf8)) == nil)
    #expect(try FlatBufferDecoder.decode(JSONValue.self, json: Data("{\"a\":".utf8)) == nil)
    #expect(RustGatewayParser.parse(etf: Data([131, 116, 0, 255, 255, 255])) == nil)
    #expect(RustGatewayParser.parse(etf: Data([131, 70, 0])) == nil)
}

@Test func `rust ETF parser matches the Swift parser`() throws {
    let codec = ETFGatewayCodec()
    let mixed: JSONValue = .object([
        "small": .number(7), "byte": .number(255), "int32": .number(-70_000), "big": .number(Double(1 << 60)),
        "negativeBig": .number(-Double(1 << 60)), "float": .number(1.5), "text": .string("日本語 🌸"),
        "yes": .bool(true), "no": .bool(false), "nothing": .null, "empty": .array([]), "emptyObject": .object([:]),
        "nested": .array([.array([.number(1), .object(["k": .array([.null])])]), .string("")]),
    ])
    var fixtures = [
        try codec.encode(GatewayEnvelope(op: 0, data: mixed, sequence: 9, eventName: "TEST")),
        try codec.encode(GatewayEnvelope(op: 11)),
        try codec.encode(GatewayEnvelope(op: 0, data: try JSONDecoder().decode(JSONValue.self, from: Data(messageJSON(3).utf8)), sequence: 5, eventName: "MESSAGE_CREATE")),
        // The official erlpack fixture (integer atoms, lists with a nil tail) and the map-key and byte-list shapes.
        try #require(Data(base64Encoded: "g3QAAAACbQAAAAJvcGEobQAAAAFkdAAAAAJtAAAAA3NlcWEHbQAAAANxb3N0AAAAA20AAAAGYWN0aXZlcwVmYWxzZW0AAAADdmVyYR1tAAAAB3JlYXNvbnNq")),
    ]
    var bigKeys = Data([131, 116, 0, 0, 0, 2])
    for part in [[109, 0, 0, 0, 2] + Array("op".utf8), [97, 0], [109, 0, 0, 0, 1] + Array("d".utf8), [116, 0, 0, 0, 3],
                 [110, 8, 1, 255, 255, 255, 255, 255, 255, 255, 127], [97, 1], [119, 3] + Array("nil".utf8), [97, 2], [98, 0, 0, 1, 0], [107, 0, 2, 0, 99]] {
        bigKeys.append(contentsOf: part)
    }
    fixtures.append(bigKeys)
    for fixture in fixtures {
        let rust = try #require(RustGatewayParser.parse(etf: fixture))
        guard case let .object(fields) = rust, case let .number(op)? = fields["op"] else { Issue.record("not an envelope"); continue }
        let swift = try codec.decode(fixture)
        #expect(Int(op) == swift.op)
        if case let .number(sequence)? = fields["s"] { #expect(Int(sequence) == swift.sequence) } else { #expect(swift.sequence == nil) }
        if case let .string(name)? = fields["t"] { #expect(name == swift.eventName) } else { #expect(swift.eventName == nil) }
        let payload: JSONValue? = if case let value? = fields["d"], value != .null { value } else { nil }
        #expect(payload == swift.data)
    }
}

// MARK: - Benchmark: SAKURACORD_NETWORK_BENCH=1 swift test -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG --filter networkStackBenchmark

/// Medians of `rounds` interleaved runs, so background load hits both sides alike.
private func compare(rounds: Int, base: () throws -> Void, rust: () throws -> Void) rethrows -> (base: Double, rust: Double) {
    let clock = ContinuousClock()
    func time(_ body: () throws -> Void) rethrows -> Double {
        let start = clock.now
        try body()
        let d = start.duration(to: clock.now)
        return Double(d.components.seconds) * 1e3 + Double(d.components.attoseconds) / 1e15
    }
    for _ in 0 ..< 5 { try base(); try rust() }
    var a: [Double] = [], b: [Double] = []
    for _ in 0 ..< rounds {
        a.append(try time(base))
        b.append(try time(rust))
    }
    return (a.sorted()[rounds / 2], b.sorted()[rounds / 2])
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SAKURACORD_NETWORK_BENCH"] == "1"))
func networkStackBenchmark() throws {
    var report = ""
    func row(_ name: String, _ result: (base: Double, rust: Double)) {
        report += String(format: "%-34@ base %8.3f ms | rust %8.3f ms  (%+.0f%%)\n", name as NSString, result.base, result.rust, (result.rust / result.base - 1) * 100)
    }
    let page50 = pageJSON(50), page100 = pageJSON(100), ready = readyJSON(guilds: 100)
    report += "fixtures: page50=\(page50.count)B page100=\(page100.count)B ready=\(ready.count)B\n"

    // REST page: JSON bytes -> [MessageDTO] (what opening a channel decodes).
    for (name, page) in [("REST page 50 -> MessageDTO", page50), ("REST page 100 -> MessageDTO", page100)] {
        row(name, try compare(rounds: 200, base: { _ = try JSONDecoder().decode(LossyList<MessageDTO>.self, from: page) },
                              rust: { _ = try FlatBufferDecoder.decode(LossyList<MessageDTO>.self, json: page) }))
    }
    // Gateway ETF (the production codec): bytes -> JSONValue tree.
    let envelope = try JSONDecoder().decode(GatewayEnvelope.self, from: ready)
    let etfReady = try ETFGatewayCodec().encode(envelope)
    row("Gateway ETF READY(100 guilds)", compare(rounds: 60, base: { _ = try? ETFGatewayCodec().decode(etfReady) },
                                                  rust: { _ = RustGatewayParser.parse(etf: etfReady) }))
    let msg = GatewayEnvelope(op: 0, data: try JSONDecoder().decode(JSONValue.self, from: Data(messageJSON(1).utf8)), sequence: 5, eventName: "MESSAGE_CREATE")
    let etfMsg = try ETFGatewayCodec().encode(msg)
    row("Gateway ETF MESSAGE_CREATE", compare(rounds: 3000, base: { _ = try? ETFGatewayCodec().decode(etfMsg) },
                                               rust: { _ = RustGatewayParser.parse(etf: etfMsg) }))
    // Gateway JSON (used by the JSON codec and tests).
    row("Gateway JSON READY(100 guilds)", compare(rounds: 20, base: { _ = try? JSONDecoder().decode(GatewayEnvelope.self, from: ready) },
                                                   rust: { _ = RustGatewayParser.parse(json: ready) }))
    // Outbound: `GatewaySession.send` parses each frame's JSON into an envelope, then ETF-encodes it. The ETF encode is
    // identical in both stacks (tiny), so the parse is what differs.
    let subscriptions = Data(("{\"op\":37,\"d\":{\"subscriptions\":{" + (0 ..< 40).map {
        "\"\(900_000_000_000_000_000 + $0)\":{\"typing\":true,\"threads\":true,\"activities\":true,\"members\":[],\"member_updates\":false,\"channels\":{\"\(111_000_000_000_000_000 + $0)\":[[0,99]]},\"thread_member_lists\":[]}"
    }.joined(separator: ",") + "}}}").utf8)
    row("Outbound op 37 JSON -> ETF frame", compare(rounds: 2000,
        base: { _ = try? ETFGatewayCodec().encode(JSONDecoder().decode(GatewayEnvelope.self, from: subscriptions)) },
        rust: { if case let .object(f)? = RustGatewayParser.parse(json: subscriptions) { _ = try? ETFGatewayCodec().encode(GatewayEnvelope(op: 37, data: f["d"])) } }))
    // Encode on its own: outbound frames are tiny, which is why that side is not worth porting.
    let heartbeat = GatewayEnvelope(op: 1, data: .number(42))
    let encode = compare(rounds: 5000, base: { _ = try? ETFGatewayCodec().encode(heartbeat) }, rust: { _ = try? ETFGatewayCodec().encode(heartbeat) })
    report += String(format: "ETF encode heartbeat (Swift, both stacks): %.4f ms\n", encode.base)
    print("\n=== NETWORK STACK BENCHMARK ===\n" + report)
    try? report.write(toFile: ProcessInfo.processInfo.environment["SAKURACORD_NETWORK_BENCH_OUT"] ?? "/dev/null", atomically: true, encoding: .utf8)
}

// MARK: - Provider-level channel open (offline): run once per stack, toggled with the `defaults` trick in rust/README.md.

private final class HistoryURLProtocol: URLProtocol, @unchecked Sendable {
    static let page = pageJSON(50)
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.page)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SAKURACORD_NETWORK_BENCH"] == "1"))
func providerChannelOpenBenchmark() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [HistoryURLProtocol.self]
    let provider = DiscordRESTProvider(credentials: TestCredentialStore(), handle: CredentialHandle(accountID: "bench"), session: URLSession(configuration: configuration))
    let clock = ContinuousClock()
    var samples: [Double] = []
    for round in 0 ..< 205 {
        let start = clock.now
        let page = try await provider.messages(in: ChannelID(rawValue: 111_111_111_111_111_111), before: nil, limit: 50)
        let d = start.duration(to: clock.now)
        if round >= 5 { samples.append(Double(d.components.seconds) * 1e3 + Double(d.components.attoseconds) / 1e15) }
        #expect(page.messages.count == 50)
    }
    samples.sort()
    print(String(format: "PROVIDEROPEN rust=%@ median %.3f ms  p10 %.3f ms", RustNetworking.isEnabled ? "on " : "off", samples[100], samples[20]))
}
