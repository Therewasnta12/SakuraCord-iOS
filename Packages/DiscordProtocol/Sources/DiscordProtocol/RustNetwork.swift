import CGatewayReceiver
import Foundation

/// The beta Rust network stack (`rust/gateway_receiver`), off by default.
public enum RustNetworking {
    public static let defaultsKey = "rustNetworkingEnabled"
    /// Read once per launch: live connections can't switch stacks, so a change applies after a restart.
    public static let isEnabled = UserDefaults.standard.bool(forKey: defaultsKey)
}

/// Runs a blocking Rust call off the cooperative pool. With `cancellable`, cancelling the task returns at
/// once and the call's result is dropped; a WebSocket read must not be dropped that way or it would swallow a message.
private final class Completion<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, any Error>?
    private var isDone = false
    private var isCancelled = false

    func install(_ continuation: CheckedContinuation<T, any Error>) {
        lock.lock()
        defer { lock.unlock() }
        if isCancelled {
            isDone = true
            continuation.resume(throwing: CancellationError())
        } else {
            self.continuation = continuation
        }
    }

    func finish(_ result: Result<T, any Error>) {
        lock.lock()
        let pending = isDone ? nil : continuation
        isDone = true
        lock.unlock()
        pending?.resume(with: result)
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let pending = isDone ? nil : continuation
        isDone = true
        lock.unlock()
        pending?.resume(throwing: CancellationError())
    }
}

enum RustBlocking {
    static func run<T: Sendable>(cancellable: Bool = false, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        let completion = Completion<T>()
        let body: @Sendable () async throws -> T = {
            try await withCheckedThrowingContinuation { continuation in
                completion.install(continuation)
                DispatchQueue.global(qos: .userInitiated).async { completion.finish(Result { try work() }) }
            }
        }
        guard cancellable else { return try await body() }
        return try await withTaskCancellationHandler(operation: body, onCancel: { completion.cancel() })
    }
}

/// The Gateway WebSocket, in Rust (`rust/gateway_receiver/src/net.rs`).
struct RustGatewayTransport: GatewayTransport {
    func connect(to url: URL, maximumMessageSize: Int) async throws -> any GatewaySocket {
        let address = url.absoluteString
        return try await RustBlocking.run {
            var handle: OpaquePointer?
            guard gw_ws_connect(address, maximumMessageSize, &handle) == 0, let handle else {
                throw URLError(.cannotConnectToHost)
            }
            return RustGatewaySocket(handle: handle)
        }
    }
}

private final class RustGatewaySocket: GatewaySocket, @unchecked Sendable {
    private let handle: OpaquePointer

    init(handle: OpaquePointer) { self.handle = handle }

    deinit { gw_ws_free(handle) }

    func receive() async throws -> GatewaySocketMessage {
        try await RustBlocking.run {
            var kind: Int32 = 0
            var out: UnsafeMutablePointer<UInt8>?
            var count = 0
            guard gw_ws_receive(self.handle, &kind, &out, &count) == 0, let out else {
                throw URLError(.networkConnectionLost)
            }
            guard kind == 0 else {
                // Binary frames (ETF, compressed) are most of the traffic: hand the Rust buffer over without copying it.
                return .data(Data(bytesNoCopy: out, count: count, deallocator: .custom { gw_free($0.assumingMemoryBound(to: UInt8.self), $1) }))
            }
            defer { gw_free(out, count) }
            return .text(String(decoding: UnsafeBufferPointer(start: out, count: count), as: UTF8.self))
        }
    }

    func send(_ data: Data) async throws {
        try await RustBlocking.run {
            let status = data.withUnsafeBytes { gw_ws_send(self.handle, $0.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(bitPattern: 1), $0.count) }
            guard status == 0 else { throw URLError(.networkConnectionLost) }
        }
    }

    func close(code: Int) async {
        _ = try? await RustBlocking.run { gw_ws_close(self.handle, Int32(code)) }
    }

    func closeCode() async -> Int? {
        let code = gw_ws_close_code(handle)
        return code < 0 ? nil : Int(code)
    }
}

/// The REST client, in Rust. Uploads and injected sessions stay on `URLSession`.
enum RustHTTPClient {
    static func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, let method = request.httpMethod else { throw URLError(.badURL) }
        let headers = (request.allHTTPHeaderFields ?? [:]).map { "\($0.key): \($0.value)" }.joined(separator: "\n")
        let body = request.httpBody ?? Data()
        let timeout = UInt32(max(1, request.timeoutInterval) * 1000)
        let (status, headerText, responseBody) = try await RustBlocking.run(cancellable: true) { () -> (Int, String, Data) in
            var out: UnsafeMutablePointer<UInt8>?
            var count = 0
            let result = body.withUnsafeBytes {
                gw_http_request(method, url.absoluteString, headers, $0.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(bitPattern: 1), $0.count, timeout, &out, &count)
            }
            switch result {
            case 0: break
            case 1: throw URLError(.badURL)
            case 2: throw URLError(.timedOut)
            default: throw URLError(.networkConnectionLost)
            }
            guard let out else { throw URLError(.badServerResponse) }
            let raw = UnsafeRawBufferPointer(start: out, count: count)
            let headerLength = Int(raw.loadUnaligned(fromByteOffset: 2, as: UInt32.self).littleEndian)
            let headerText = String(decoding: UnsafeRawBufferPointer(rebasing: raw[6 ..< 6 + headerLength]), as: UTF8.self)
            let bodyStart = out + 6 + headerLength
            let bodyCount = count - 6 - headerLength
            let status = Int(raw.loadUnaligned(as: UInt16.self).littleEndian)
            guard bodyCount > 0 else {
                gw_free(out, count)
                return (status, headerText, Data())
            }
            // The body is the bulk of the reply: keep it in the Rust buffer and free the whole buffer when the Data goes.
            return (status, headerText, Data(bytesNoCopy: bodyStart, count: bodyCount, deallocator: .custom { _, _ in gw_free(out, count) }))
        }
        var fields: [String: String] = [:]
        for line in headerText.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon])
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            fields[name] = fields[name].map { "\($0), \(value)" } ?? value
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields) else {
            throw URLError(.badServerResponse)
        }
        return (responseBody, response)
    }
}
