import CSakuraSigner
import Foundation

/// Everything one re-signing run needs. Paths are file-system paths; the pairing file and signing identity travel as
/// bytes so they never leave the Keychain for disk.
public struct SignerRequest: Encodable, Sendable {
    public var appleID: String
    public var password: String
    public var ipaPath: String
    public var pairing: [UInt8]
    /// The .p12's certificate (DER) and its RSA private key (PKCS#1).
    public var certificate: [UInt8]
    public var privateKey: [UInt8]
    /// Holds Apple's two anisette libraries; see `Signer.extractLibraries`.
    public var libraryDir: String
    /// Receives the anisette state, and must persist between runs.
    public var stateDir: String
    /// The team the installed copy was signed for, if known; a certificate from another team would install a second copy.
    public var installedTeam: String?
    /// This device's own address through the loopback VPN.
    public var deviceAddress: String
    /// Public anisette v3 servers, tried in order; empty runs the signer's own on this device.
    public var anisetteURLs: [String]

    public init(
        appleID: String, password: String, ipaPath: String, pairing: Data, certificate: Data, privateKey: Data,
        libraryDir: String, stateDir: String, installedTeam: String?, deviceAddress: String, anisetteURLs: [String]
    ) {
        self.appleID = appleID
        self.password = password
        self.ipaPath = ipaPath
        self.pairing = Array(pairing)
        self.certificate = Array(certificate)
        self.privateKey = Array(privateKey)
        self.libraryDir = libraryDir
        self.stateDir = stateDir
        self.installedTeam = installedTeam
        self.deviceAddress = deviceAddress
        self.anisetteURLs = anisetteURLs
    }

    private enum CodingKeys: String, CodingKey {
        case appleID = "apple_id", password, ipaPath = "ipa_path", pairing, certificate, privateKey = "private_key"
        case libraryDir = "library_dir", stateDir = "state_dir", installedTeam = "installed_team", deviceAddress = "device_address", anisetteURLs = "anisette_urls"
    }
}

public enum SignerEvent: Sendable {
    public struct PhoneNumber: Decodable, Sendable, Identifiable {
        public let id: UInt32
        public let number: String
    }

    case progress(message: String, fraction: Double)
    /// Answer with the verification code, "devices" or "sms:<id>" to have it sent elsewhere, or nil to cancel.
    case twoFactor(sms: Bool, number: String?, numbers: [PhoneNumber], error: String?)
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
