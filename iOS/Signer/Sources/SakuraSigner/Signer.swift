import CSakuraSigner
import Foundation

/// Everything one re-signing run needs. Paths are file-system paths; the pairing file and signing identity travel as
/// bytes so they never leave the Keychain for disk.
public struct SignerRequest: Encodable, Sendable {
    public var appleID: String
    public var password: String
    /// The release's IPA, which the signer downloads.
    public var ipaURL: String
    /// Shown while the IPA downloads, such as the release's name.
    public var title: String
    public var pairing: [UInt8]
    /// The .p12's certificate (DER) and its RSA private key (PKCS#1).
    public var certificate: [UInt8]
    public var privateKey: [UInt8]
    /// Holds Apple's two anisette libraries, which the signer downloads on its first on-device anisette run.
    public var libraryDir: String
    /// Receives the anisette state, and must persist between runs.
    public var stateDir: String
    /// The team the installed copy was signed for, if known; a certificate from another team would install a second copy.
    public var installedTeam: String?
    /// This device's own address through the loopback VPN.
    public var deviceAddress: String
    /// Public anisette v3 servers, tried in order; empty runs the signer's own on this device.
    public var anisetteURLs: [String]
    /// Holds the user's own app icon, added to the release before it is signed.
    public var iconDir: String?
    /// Only checks the Apple ID; nothing is downloaded, signed or installed.
    private var signInOnly = false

    public static func signIn(
        appleID: String, password: String, libraryDir: String, stateDir: String, deviceAddress: String, anisetteURLs: [String]
    ) -> SignerRequest {
        var request = SignerRequest(
            appleID: appleID, password: password, ipaURL: URL(filePath: "/"), title: "", pairing: Data(), certificate: Data(), privateKey: Data(),
            libraryDir: libraryDir, stateDir: stateDir, installedTeam: nil, deviceAddress: deviceAddress, anisetteURLs: anisetteURLs
        )
        request.signInOnly = true
        return request
    }

    public init(
        appleID: String, password: String, ipaURL: URL, title: String, pairing: Data, certificate: Data, privateKey: Data,
        libraryDir: String, stateDir: String, installedTeam: String?, deviceAddress: String, anisetteURLs: [String], iconDir: String? = nil
    ) {
        self.appleID = appleID
        self.password = password
        self.ipaURL = ipaURL.absoluteString
        self.title = title
        self.pairing = Array(pairing)
        self.certificate = Array(certificate)
        self.privateKey = Array(privateKey)
        self.libraryDir = libraryDir
        self.stateDir = stateDir
        self.installedTeam = installedTeam
        self.deviceAddress = deviceAddress
        self.anisetteURLs = anisetteURLs
        self.iconDir = iconDir
    }

    private enum CodingKeys: String, CodingKey {
        case appleID = "apple_id", password, ipaURL = "ipa_url", title, pairing, certificate, privateKey = "private_key"
        case libraryDir = "library_dir", stateDir = "state_dir", installedTeam = "installed_team", deviceAddress = "device_address", anisetteURLs = "anisette_urls", signInOnly = "sign_in_only", iconDir = "icon_dir"
    }
}

public enum SignerEvent: Sendable {
    public struct PhoneNumber: Decodable, Sendable, Identifiable {
        public let id: UInt32
        public let number: String
    }

    case progress(message: String, fraction: Double)
    /// A download, with the bytes received and the total when the server gives one.
    case download(message: String, received: Int64, total: Int64?)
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
        let received: Int64?
        let total: Int64?
        let sms: Bool?
        let number: String?
        let error: String?
        let numbers: [SignerEvent.PhoneNumber]?
    }

    private final class Handler: Sendable {
        let handle: @Sendable (SignerEvent) -> String?
        init(_ handle: @escaping @Sendable (SignerEvent) -> String?) { self.handle = handle }
    }

    /// Downloads, signs and installs the IPA. `handler` runs on a background thread and may block while it asks the user.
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
                    case "download": .download(message: wire.message ?? "", received: wire.received ?? 0, total: wire.total)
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

    private static func take(_ message: UnsafeMutablePointer<CChar>?) -> String? {
        guard let message else { return nil }
        defer { sakura_signer_free(message) }
        return String(cString: message)
    }
}
