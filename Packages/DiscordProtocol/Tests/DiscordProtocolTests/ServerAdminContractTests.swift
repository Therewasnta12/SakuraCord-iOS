import Foundation
import Synchronization
import Testing
import SakuraCordModels
@testable import DiscordProtocol

struct ServerAdminContractTests {
    private let guildID = GuildID(rawValue: 900)

    @Test func `confirmation requests keep the session and send the change again only with its token`() async throws {
        let capture = AdminRequestCapture()
        let provider = try await makeProvider(capture.id)
        let error = await #expect(throws: ServerAdminError.self) {
            try await provider.performServerAdmin(.deleteServer, in: guildID, reason: nil, verification: nil)
        }
        // A security key alone can't be completed here, but its backup codes can.
        #expect(error == .verificationRequired(.init(ticket: "ticket", methods: [.totp, .backup])))
        #expect(await !provider.requestSafetyCircuitIsOpen)
        let token = try await provider.verifyServerAdmin(ticket: "ticket", method: .totp, code: "123456")
        try await provider.performServerAdmin(.deleteServer, in: guildID, reason: nil, verification: token)
        let requests = capture.requests
        #expect(requests.map { "\($0.httpMethod!) \($0.url!.path)" } == [
            "DELETE /api/v9/guilds/900", "POST /api/v9/mfa/finish", "DELETE /api/v9/guilds/900"
        ])
        #expect(requests[0].value(forHTTPHeaderField: "X-Discord-MFA-Authorization") == nil)
        #expect(requests[2].value(forHTTPHeaderField: "X-Discord-MFA-Authorization") == "mfa-token")
        await provider.disconnect()
    }

    @Test func `a refused or unanswered change is sent once`() async throws {
        let capture = AdminRequestCapture()
        let provider = try await makeProvider(capture.id)
        for user: UInt64 in [403, 500, 599] {
            await #expect(throws: (any Error).self) {
                try await provider.performServerAdmin(.kick(.init(rawValue: user)), in: guildID, reason: "Spam & links\né", verification: nil)
            }
        }
        #expect(capture.requests.map(\.url!.lastPathComponent) == ["403", "500", "599"])
        #expect(capture.requests[0].value(forHTTPHeaderField: "X-Audit-Log-Reason") == "Spam%20%26%20links%0A%C3%A9")
        #expect(await !provider.requestSafetyCircuitIsOpen)
        await provider.disconnect()
    }

    @Test func `whole-value writes keep what someone else set`() async throws {
        let capture = AdminRequestCapture()
        let provider = try await makeProvider(capture.id)
        var edit = ServerRoleEdit()
        edit.granted = DiscordPermissionBits.kickMembers
        edit.revoked = DiscordPermissionBits.sendMessages
        try await provider.performServerAdmin(.updateRole(.init(rawValue: 20), edit), in: guildID, reason: nil, verification: nil)
        try await provider.performServerAdmin(.setFeature(.invitesPaused, isEnabled: true), in: guildID, reason: nil, verification: nil)
        try await provider.performServerAdmin(.updateScreening(isEnabled: true, rules: ["Be kind"]), in: guildID, reason: nil, verification: nil)
        try await provider.performServerAdmin(.moveRoles([.init(rawValue: 20): 3]), in: guildID, reason: nil, verification: nil)
        let bodies = try capture.requests.filter { $0.httpMethod == "PATCH" }.map { try JSONDecoder().decode(JSONValue.self, from: $0.httpBody!) }
        try #require(bodies.count == 4)
        // The server's role had View Channel (1024) and Send Messages (2048).
        #expect(bodies[0] == .object(["permissions": .string("1026")]))
        #expect(bodies[1] == .object(["features": .array([.string("INVITES_DISABLED"), .string("NEWS")])]))
        guard case let .object(screening) = bodies[2], case let .array(fields) = screening["form_fields"] else {
            Issue.record("Missing screening form")
            return
        }
        #expect(fields.count == 2)
        #expect(fields.last == .object(["field_type": .string("PARAGRAPH"), "label": .string("Why join?")]))
        #expect(bodies[3] == .array([.object(["id": .string("20"), "position": .number(3)])]))
        await provider.disconnect()
    }

    @Test func `audit entries read role changes and unknown shapes`() async throws {
        let capture = AdminRequestCapture()
        let provider = try await makeProvider(capture.id)
        let page = try await provider.serverAuditLog(in: guildID, query: .init(actionType: 25, targetID: .init(rawValue: 7)))
        let query = URLComponents(url: capture.requests[0].url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(Set(query.map(\.description)) == ["limit=50", "target_id=7", "action_type=25"])
        #expect(page.entries.first?.changes == [
            .init(key: "$add", oldValue: nil, newValue: "Moderator"), .init(key: "nsfw", oldValue: "Off", newValue: "On")
        ])
        #expect(page.users[.init(rawValue: 902)]?.displayName == "Mod")
        await provider.disconnect()
    }

    private func makeProvider(_ accountID: String) async throws -> DiscordRESTProvider {
        let socket = ReadyGatewaySocket()
        await socket.push(gatewayMessage(op: 10, data: .object(["heartbeat_interval": .number(60_000)])))
        await socket.push(gatewayMessage(op: 0, data: .object([
            "session_id": .string("admin-session"), "resume_gateway_url": .string("wss://gateway.discord.gg")
        ]), sequence: 1, eventName: "READY"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AdminURLProtocol.self]
        let provider = DiscordRESTProvider(credentials: AdminCredentialStore(), handle: .init(accountID: accountID),
            session: URLSession(configuration: configuration), gatewayTransport: ReadyGatewayTransport(socket: socket),
            installationID: "fixture-installation")
        try await provider.startGateway()
        #expect(await eventually { await provider.gatewaySession?.snapshot().sessionID == "admin-session" })
        return provider
    }
}

private actor AdminCredentialStore: CredentialStore {
    func store(_ credential: Data, accountID: String) async throws -> CredentialHandle { .init(accountID: accountID) }
    func credential(for handle: CredentialHandle) async throws -> Data { Data(handle.accountID.utf8) }
    func remove(_ handle: CredentialHandle) async throws {}
    func handles() async throws -> [CredentialHandle] { [] }
}

private final class AdminRequestCapture {
    let id = UUID().uuidString
    private final class Storage: Sendable { let requests = Mutex<[URLRequest]>([]) }
    private let storage = Storage()
    private var observer: (any NSObjectProtocol)?
    init() {
        let storage = storage, id = id
        observer = NotificationCenter.default.addObserver(forName: AdminURLProtocol.captured, object: nil, queue: nil) { notification in
            guard let request = notification.object as? URLRequest, request.value(forHTTPHeaderField: "Authorization") == id else { return }
            storage.requests.withLock { $0.append(request) }
        }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    var requests: [URLRequest] { storage.requests.withLock { $0 } }
}

private final class AdminURLProtocol: URLProtocol, @unchecked Sendable {
    static let captured = Notification.Name("ServerAdminContractRequest")
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var captured = request
        if let stream = request.httpBodyStream {
            var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            stream.open()
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
            stream.close()
            captured.httpBody = data
        }
        NotificationCenter.default.post(name: Self.captured, object: captured)
        let (status, body) = reply()
        guard status != 599 else {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if status != 204 { client?.urlProtocol(self, didLoad: Data(body.utf8)) }
        client?.urlProtocolDidFinishLoading(self)
    }

    private func reply() -> (Int, String) {
        let path = request.url!.path.replacingOccurrences(of: "/api/v9", with: "")
        switch (request.httpMethod!, path) {
        case ("DELETE", "/guilds/900"):
            return request.value(forHTTPHeaderField: "X-Discord-MFA-Authorization") != nil ? (204, "") : (401, """
            {"message":"Two factor is required for this operation","code":60003,"mfa":{"ticket":"ticket","methods":[
             {"type":"webauthn","challenge":"{}","backup_codes_allowed":true},{"type":"totp","backup_codes_allowed":true}]}}
            """)
        case ("POST", "/mfa/finish"): return (200, #"{"token":"mfa-token"}"#)
        case ("DELETE", "/guilds/900/members/403"): return (403, #"{"code":50013,"message":"Missing Permissions"}"#)
        case ("DELETE", "/guilds/900/members/500"): return (500, "{}")
        case ("DELETE", _): return (599, "")
        case ("GET", "/guilds/900/roles"): return (200, #"[{"id":"20","name":"Helper","position":1,"color":0,"hoist":false,"permissions":"3072"}]"#)
        case ("GET", "/guilds/900/member-verification"):
            return (200, """
            {"form_fields":[{"field_type":"TERMS","label":"Rules","values":["Old"]},{"field_type":"PARAGRAPH","label":"Why join?"}]}
            """)
        case ("GET", "/guilds/900/audit-logs"):
            return (200, """
            {"audit_log_entries":[{"id":"1","action_type":25,"user_id":"902","target_id":"7","changes":[
              {"key":"$add","new_value":[{"id":"20","name":"Moderator"}]},{"key":"nsfw","old_value":false,"new_value":true}],
              "options":{"count":"1"}}],
             "users":[{"id":"902","username":"mod","global_name":"Mod"}],"webhooks":[]}
            """)
        default: return (200, #"{"id":"900","name":"Test","features":["NEWS"]}"#)
        }
    }
}
