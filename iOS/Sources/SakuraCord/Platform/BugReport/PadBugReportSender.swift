import CryptoKit
import Foundation

/// Leaves a report on the ntfy.sh relay for the developer's computer to collect, so neither learns the other's
/// address. Each piece is sealed to the developer's public key, so the relay and other readers can't open it.
nonisolated enum PadBugReportSender {
    private static let publicKey = "yrNGfNjR1y4c4xAK+wuyF6FS2NjKcGYg5wJ2Z5ejBzI="
    private static let relay = URL(string: "https://ntfy.sh/sakurareport-cblbifik7i2owf3hvom60y8s")!
    /// Keeps a sealed, base64 piece under the relay's 4,096 bytes; longer messages become files it drops sooner.
    private static let pieceSize = 2900
    private static let mostPieces = 20

    enum Failure: LocalizedError {
        case tooLong, busy, rejected

        var errorDescription: String? {
            switch self {
            case .tooLong: "This report is too long to send. Shorten it or turn off diagnostics."
            case .busy: "Too many reports from this network. Try again later."
            case .rejected: "The report couldn't be sent. Try again later."
            }
        }
    }

    static func send(_ report: Data) async throws {
        guard let data = Data(base64Encoded: publicKey) else { throw Failure.rejected }
        let key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: data)
        let packed = try (report as NSData).compressed(using: .zlib) as Data
        let count = (packed.count + pieceSize - 1) / pieceSize
        guard count <= mostPieces else { throw Failure.tooLong }
        let id = withUnsafeBytes(of: UUID().uuid) { Data($0) }

        for index in 0..<count {
            let start = packed.startIndex + index * pieceSize
            let piece = id + Data([UInt8(index), UInt8(count)]) + packed[start..<min(start + pieceSize, packed.endIndex)]
            var sender = try HPKE.Sender(
                recipientKey: key, ciphersuite: .Curve25519_SHA256_ChachaPoly, info: Data("SakuraCord bug report".utf8))
            var request = URLRequest(url: relay)
            request.httpMethod = "POST"
            // No copy to Google's push service.
            request.setValue("no", forHTTPHeaderField: "X-Firebase")
            request.httpBody = (sender.encapsulatedKey + (try sender.seal(piece))).base64EncodedData()
            let (_, response) = try await URLSession.shared.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: continue
            case 429: throw Failure.busy
            default: throw Failure.rejected
            }
        }
    }
}
