import CSakuraSigner
import Foundation

/// Everything one re-signing run needs. Paths are file-system paths.
public struct SignerRequest: Encodable, Sendable {
    public var appleID: String
    public var password: String
    public var ipaPath: String
    public var pairingFile: String
    /// Holds Apple's two anisette libraries; see `Signer.extractLibraries`.
    public var libraryDir: String
    /// Receives the anisette state and the signing certificate, and must persist between runs.
    public var stateDir: String
    /// This device's own address through the loopback VPN.
    public var deviceAddress: String
    /// A public anisette v3 server to use instead of the signer's own; nil keeps everything on this device.
    public var anisetteURL: String?
    /// Holds `certificate.der` and `key.der` (PKCS#1) to sign with instead of a certificate requested from Apple.
    public var identityDir: String?

    public init(
        appleID: String, password: String, ipaPath: String, pairingFile: String,
        libraryDir: String, stateDir: String, deviceAddress: String, anisetteURL: String? = nil, identityDir: String? = nil
    ) {
        self.appleID = appleID
        self.password = password
        self.ipaPath = ipaPath
        self.pairingFile = pairingFile
        self.libraryDir = libraryDir
        self.stateDir = stateDir
        self.deviceAddress = deviceAddress
        self.anisetteURL = anisetteURL
        self.identityDir = identityDir
    }

    private enum CodingKeys: String, CodingKey {
        case appleID = "apple_id", password, ipaPath = "ipa_path", pairingFile = "pairing_file"
        case libraryDir = "library_dir", stateDir = "state_dir", deviceAddress = "device_address", anisetteURL = "anisette_url"
        case identityDir = "identity_dir"
    }
}

public enum SignerEvent: Sendable {
    public struct Certificate: Decodable, Sendable, Identifiable {
        public let name: String?
        public let machine: String?
        public let serial: String?
        public var id: String { serial ?? "" }
    }

    public struct PhoneNumber: Decodable, Sendable, Identifiable {
        public let id: UInt32
        public let number: String
    }

    case progress(message: String, fraction: Double)
    /// Answer with the verification code, "devices" or "sms:<id>" to have it sent elsewhere, or nil to cancel.
    case twoFactor(sms: Bool, number: String?, numbers: [PhoneNumber], error: String?)
    /// Apple's certificate limit is reached. Answer with the serial of one to revoke, or nil to cancel.
    case certificates([Certificate])
}

public struct SignerError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }

    public init(message: String) {
        self.message = message
    }
}

public enum Signer {
    private struct WireEvent: Decodable {
        let type: String
        let message: String?
        let fraction: Double?
        let sms: Bool?
        let number: String?
        let error: String?
        let certificates: [SignerEvent.Certificate]?
        let numbers: [SignerEvent.PhoneNumber]?
    }

    private final class Handler: Sendable {
        let handle: @Sendable (SignerEvent) -> String?
        init(_ handle: @escaping @Sendable (SignerEvent) -> String?) { self.handle = handle }
    }

    /// Signs and installs the IPA. `handler` runs on a background thread and may block while it asks the user.
    /// On success the system replaces the running app, so this may never return.
    public static func run(_ request: SignerRequest, handler: @escaping @Sendable (SignerEvent) -> String?) async throws {
        let json = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
        let box = Unmanaged.passRetained(Handler(handler))
        defer { box.release() }
        // The call blocks for the whole run, so it gets its own thread rather than a cooperative one.
        let failure: String? = await withCheckedContinuation { continuation in
            Thread.detachNewThread {
                let result = sakura_signer_run(json, { context, event in
                    guard let context, let event,
                          let wire = try? JSONDecoder().decode(WireEvent.self, from: Data(String(cString: event).utf8))
                    else { return nil }
                    let parsed: SignerEvent? = switch wire.type {
                    case "progress": .progress(message: wire.message ?? "", fraction: wire.fraction ?? 0)
                    case "two_factor": .twoFactor(sms: wire.sms ?? false, number: wire.number, numbers: wire.numbers ?? [], error: wire.error)
                    case "certificates": .certificates(wire.certificates ?? [])
                    default: nil
                    }
                    guard let parsed else { return nil }
                    return Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue().handle(parsed).flatMap { strdup($0) }
                }, box.toOpaque())
                continuation.resume(returning: take(result))
            }
        }
        if let failure { throw SignerError(message: failure) }
    }

    /// Copies Apple's anisette libraries out of a downloaded Apple Music for Android package.
    public static func extractLibraries(apk: URL, to directory: URL) throws {
        if let failure = take(sakura_signer_extract_libraries(apk.path, directory.path)) {
            throw SignerError(message: failure)
        }
    }

    private static func take(_ message: UnsafeMutablePointer<CChar>?) -> String? {
        guard let message else { return nil }
        defer { sakura_signer_free(message) }
        return String(cString: message)
    }
}
