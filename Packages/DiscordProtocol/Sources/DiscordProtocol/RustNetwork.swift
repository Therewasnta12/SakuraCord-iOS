import CGatewayReceiver
import Foundation

/// The beta Rust network stack (`rust/gateway_receiver`), off by default.
public enum RustNetworking {
    public static let defaultsKey = "rustNetworkingEnabled"
    /// Read once per launch: live connections can't switch stacks, so a change applies after a restart.
    public static let isEnabled = UserDefaults.standard.bool(forKey: defaultsKey)
}

/// Runs a blocking Rust call off the cooperative pool.
enum RustBlocking {
    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result { try work() }) }
        }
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
