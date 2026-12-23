import CryptoKit
import Foundation
import Network

/// Sends a report straight to the developer's Mac on the same Wi-Fi network, found by Bonjour.
/// Sealed to its public key, so anything else advertising the same name can't read it or fake a receipt.
nonisolated enum PadBugReportSender {
    private static let publicKey = "yrNGfNjR1y4c4xAK+wuyF6FS2NjKcGYg5wJ2Z5ejBzI="

    struct Unreachable: LocalizedError {
        var errorDescription: String? { "Couldn't reach the developer's computer. It must be on the same Wi-Fi." }
    }

    static func send(_ report: Data) async throws {
        guard let key = Data(base64Encoded: publicKey) else { throw Unreachable() }
        var sender = try HPKE.Sender(
            recipientKey: Curve25519.KeyAgreement.PublicKey(rawRepresentation: key),
            ciphersuite: .Curve25519_SHA256_ChachaPoly, info: Data("SakuraCord bug report".utf8))
        let sealed = sender.encapsulatedKey + (try sender.seal(report))
        let message = withUnsafeBytes(of: UInt32(sealed.count).bigEndian) { Data($0) } + sealed
        let receipt = Data(SHA256.hash(data: report))

        let connection = NWConnection(
            to: .service(name: "SakuraCord Reports", type: "_sakurareport._tcp", domain: "local.", interface: nil),
            using: .tcp)
        let queue = DispatchQueue(label: "dev.sakuracord.bug-report")
        defer { connection.cancel() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.start(queue: queue)
            // A missing Mac leaves the connection waiting for ever; cancelling ends the receive below.
            queue.asyncAfter(deadline: .now() + 15) { connection.cancel() }
            connection.send(content: message, completion: .contentProcessed { _ in })
            connection.receive(minimumIncompleteLength: receipt.count, maximumLength: receipt.count) { data, _, _, _ in
                continuation.resume(with: data == receipt ? .success(()) : .failure(Unreachable()))
            }
        }
    }
}
