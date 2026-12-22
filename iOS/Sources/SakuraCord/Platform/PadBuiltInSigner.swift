import SakuraSigner
import Security
import SwiftUI
import UIKit
import Synchronization
import UniformTypeIdentifiers

/// Re-signs and reinstalls this app from inside the app, with the user's Apple ID and their own .p12 certificate.
///
/// Installing over the running app goes through the device's own install service, which is only reachable
/// with a pairing file from a computer and a loopback VPN such as StosVPN. The password, pairing file, certificate
/// and private key live only in this device's Keychain.
@MainActor
@Observable
final class PadBuiltInSigner {
    enum Purpose {
        case update, resign
    }

    /// The stages a run moves through, in order, for the progress checklist.
    enum Step: Int, CaseIterable, Comparable {
        case download, signIn, sign, install

        var title: String {
            switch self {
            case .download: "Download"
            case .signIn: "Sign In to Apple"
            case .sign: "Sign"
            case .install: "Install"
            }
        }

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    static let shared = PadBuiltInSigner()

    private static let appleIDKey = "dev.sakuracord.signer.apple-id"
    private static let automaticKey = "dev.sakuracord.signer.automatic"
    private static let autoUpdateKey = "dev.sakuracord.signer.auto-update"
    private static let anisetteServerKey = "dev.sakuracord.signer.anisette-server"
    private static let attemptKey = "dev.sakuracord.signer.last-automatic-attempt"
    private static let keychainService = "dev.sakuracord.signer"
    /// Keychain accounts for the imported files; an Apple ID, the password's account, never takes these forms.
    private static let pairingAccount = "pairing-file", certificateAccount = "certificate", keyAccount = "private-key"
    /// Apple Music for Android carries the only copy of Apple's anisette library that can be run outside Apple's own systems.
    private static let anisetteSource = URL(string: "https://apps.mzstatic.com/content/android-apple-music-apk/applemusic.apk")!
    /// Picks `anisetteServer` to run the signer's own anisette server, which Apple currently refuses (error -29003).
    static let onDeviceAnisette = "device"
    /// SideStore's anisette v3 servers (kind 2 in servers.sidestore.io/servers.json), in the order a run tries them.
    /// shortcut: a fixed copy of that list; read it at run time if these start going away.
    static let publicAnisetteServers = [
        ("SideStore", "https://ani.sidestore.io"),
        ("SideStore (.app)", "https://ani.sidestore.app"),
        ("SideStore (.zip)", "https://ani.sidestore.zip"),
        ("SideStore (.xyz)", "https://ani.846969.xyz"),
        ("SideStore (New)", "https://new.ani.sidestore.io"),
    ]
    /// The address StosVPN and LocalDevVPN give this device.
    private static let deviceAddress = "10.7.0.1"

    /// Pasted with a stray space or newline, an Apple ID fails to sign in and is blamed on the password.
    var appleID = UserDefaults.standard.string(forKey: appleIDKey) ?? "" {
        didSet {
            let trimmed = appleID.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != appleID { appleID = trimmed }
            UserDefaults.standard.set(appleID, forKey: Self.appleIDKey)
        }
    }
    var isAutomatic = UserDefaults.standard.bool(forKey: automaticKey) {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: Self.automaticKey) }
    }
    /// The anisette server tried first: a public one's address, a custom address, or `onDeviceAnisette`. A public
    /// server sees a random device ID and this device's address, never the Apple ID or password.
    var anisetteServer = UserDefaults.standard.string(forKey: anisetteServerKey) ?? publicAnisetteServers[0].1 {
        didSet { UserDefaults.standard.set(anisetteServer, forKey: Self.anisetteServerKey) }
    }
    var installsUpdatesAutomatically = UserDefaults.standard.bool(forKey: autoUpdateKey) {
        didSet { UserDefaults.standard.set(installsUpdatesAutomatically, forKey: Self.autoUpdateKey) }
    }
    private(set) var hasPassword = false
    private(set) var hasPairingFile = false
    /// The subject of the imported .p12 certificate, which every run signs with.
    private(set) var certificateName: String?
    private(set) var isRunning = false
    private(set) var purpose = Purpose.update
    private(set) var target: PadRelease?
    private(set) var step = Step.download
    private(set) var status: String?
    /// Download progress; nil while a stage has no measurable progress.
    private(set) var fraction: Double?
    private(set) var detail: String?
    private(set) var failure: String?
    private(set) var finished: Purpose?
    private var answer: (@Sendable (String?) -> Void)?

    private let directory = URL.applicationSupportDirectory.appending(path: "Signer")
    private var libraries: URL { directory.appending(path: "lib") }

    /// The first thing setup still lacks, named so the settings row doesn't read as being signed out.
    var missingItem: String? {
        if appleID.isEmpty { return "Apple ID" }
        if !hasPassword { return "Password" }
        if !hasPairingFile { return "Pairing File" }
        return certificateName == nil ? "Certificate" : nil
    }

    var isConfigured: Bool { missingItem == nil }

    private var stateDirectory: URL { directory.appending(path: "state") }

    /// The servers to try, in order, and the folder their state lives in. The public servers share one backend and
    /// so one device identity, kept apart from the on-device and custom ones, which another backend would reject.
    private var anisette: (urls: [String], state: URL) {
        let publicServers = Self.publicAnisetteServers.map(\.1)
        if anisetteServer == Self.onDeviceAnisette { return ([], stateDirectory.appending(path: "device")) }
        if publicServers.contains(anisetteServer) {
            // The chosen one first, then the rest, so a run gets past a server that is down.
            return ([anisetteServer] + publicServers.filter { $0 != anisetteServer }, stateDirectory.appending(path: "public"))
        }
        // A custom address still being typed falls back to the public servers rather than failing the run.
        guard let url = URL(string: anisetteServer), url.scheme?.hasPrefix("http") == true, let host = url.host() else {
            return (publicServers, stateDirectory.appending(path: "public"))
        }
        return ([anisetteServer], stateDirectory.appending(path: "custom").appending(path: host))
    }

    var automaticSummary: String {
        if installsUpdatesAutomatically { "On" } else if isAutomatic { "Re-sign Only" } else { "Off" }
    }

    private init() {
        moveFilesToKeychain()
        hasPairingFile = Self.keychainData(Self.pairingAccount) != nil
        hasPassword = password() != nil
        certificateName = Self.keychainData(Self.certificateAccount).flatMap(Self.subject(of:))
    }

    // MARK: Keychain

    private static func keychainQuery(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService, kSecAttrAccount: account]
    }

    private static func keychainData(_ account: String) -> Data? {
        var item: CFTypeRef?
        let query = keychainQuery(account).merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    /// Replaces the item; nil only deletes it.
    @discardableResult
    private static func setKeychainData(_ data: Data?, _ account: String) -> Bool {
        SecItemDelete(keychainQuery(account) as CFDictionary)
        guard let data else { return true }
        let item = keychainQuery(account).merging([
            kSecValueData: data,
            // Not synced, not in backups, and unreadable while the device is locked.
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Earlier versions kept the pairing file and the .p12's certificate and key as files, and the signer copied the
    /// key into its state. Each file is deleted once the Keychain holds it, so a failed move leaves it to try again.
    private func moveFilesToKeychain() {
        let manager = FileManager.default
        let pairing = directory.appending(path: "pairing.plist")
        if let data = try? Data(contentsOf: pairing),
           let stored = try? PropertyListSerialization.propertyList(from: data, options: 0, format: nil) as? [String: Any],
           let fixed = try? PropertyListSerialization.data(fromPropertyList: Self.normalized(stored), format: .xml, options: 0),
           Self.setKeychainData(fixed, Self.pairingAccount) {
            try? manager.removeItem(at: pairing)
        }
        let identity = directory.appending(path: "identity")
        if let certificate = try? Data(contentsOf: identity.appending(path: "certificate.der")),
           let key = try? Data(contentsOf: identity.appending(path: "key.der")),
           Self.setKeychainData(certificate, Self.certificateAccount), Self.setKeychainData(key, Self.keyAccount) {
            try? manager.removeItem(at: identity)
        }
        UserDefaults.standard.removeObject(forKey: "dev.sakuracord.signer.certificate-name")
        // Older builds kept a shared anisette state and a private key per Apple ID at the top level.
        for file in (try? manager.contentsOfDirectory(at: stateDirectory, includingPropertiesForKeys: nil)) ?? []
        where !["public", "device", "custom"].contains(file.lastPathComponent) {
            try? manager.removeItem(at: file)
        }
    }

    private static func subject(of certificate: Data) -> String? {
        SecCertificateCreateWithData(nil, certificate as CFData).map { SecCertificateCopySubjectSummary($0) as String? ?? "Certificate" }
    }

    // MARK: Credentials

    private func password() -> String? {
        Self.keychainData(appleID).flatMap { String(data: $0, encoding: .utf8) }
    }

    func savePassword(_ password: String) {
        hasPassword = Self.setKeychainData(Data(password.utf8), appleID)
    }

    func forgetPassword() {
        Self.setKeychainData(nil, appleID)
        hasPassword = false
    }

    /// Reads the certificate and RSA key out of a .p12 into the Keychain; every run signs with them.
    /// Security.framework reads every encryption the format has used, which is why the signer isn't handed the file.
    func importCertificate(from url: URL, password: String) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            var items: CFArray?
            let file = try Data(contentsOf: url) as CFData
            var status = errSecAuthFailed
            // Security.framework rejects a file with no password unless that is given as a lone NUL character, which
            // is how a Keychain or iloader export with a blank password is read. A typed password is tried as it is, then
            // without pasted-in whitespace and in both Unicode forms, since the .p12 encodes the exact characters.
            let typed = password.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidates = password.isEmpty
                ? ["", "\u{0}"]
                : [password, typed, typed.precomposedStringWithCanonicalMapping, typed.decomposedStringWithCanonicalMapping]
            for candidate in candidates where status == errSecAuthFailed {
                status = SecPKCS12Import(file, [kSecImportExportPassphrase: candidate, kSecImportToMemoryOnly: true] as CFDictionary, &items)
            }
            guard status == errSecSuccess else {
                failure = status == errSecAuthFailed
                    ? "That password doesn't open the certificate."
                    : "That isn't a .p12 certificate (\(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"))."
                return
            }
            guard let value = (items as? [[String: Any]])?.first?[kSecImportItemIdentity as String] else {
                failure = "The .p12 has no certificate with a private key."
                return
            }
            let identity = unsafeDowncast(value as AnyObject, to: SecIdentity.self)
            var certificate: SecCertificate?
            var key: SecKey?
            guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate,
                  SecIdentityCopyPrivateKey(identity, &key) == errSecSuccess, let key,
                  let keyData = SecKeyCopyExternalRepresentation(key, nil) as Data?
            else {
                failure = "The certificate's private key can't be read. Export the .p12 again with its key."
                return
            }
            let certificateData = SecCertificateCopyData(certificate) as Data
            guard Self.setKeychainData(certificateData, Self.certificateAccount), Self.setKeychainData(keyData, Self.keyAccount) else {
                removeCertificate()
                failure = "Couldn't save the certificate in the Keychain. Unlock your iPhone and try again."
                return
            }
            certificateName = Self.subject(of: certificateData)
            failure = nil
        } catch {
            failure = "Couldn't import the certificate: \(error.localizedDescription)"
        }
    }

    func removeCertificate() {
        Self.setKeychainData(nil, Self.certificateAccount)
        Self.setKeychainData(nil, Self.keyAccount)
        certificateName = nil
    }

    /// Forgets the device registration Apple was sent, so the next run registers this phone afresh. A rejected
    /// registration is otherwise sent again every time. The libraries and everything in the Keychain are kept.
    func resetSignInData() {
        guard !isRunning else { return }
        try? FileManager.default.removeItem(at: directory.appending(path: "state"))
        failure = nil
    }

    /// The signer's parser requires a Wi-Fi address (which a TCP connection never uses), and reads the escrow bag only
    /// as data and the UDID only as text; other pairing tools leave the first out or write the others as something else.
    private static func normalized(_ pairing: [String: Any]) -> [String: Any] {
        // Like SideStore, keep only the pairing keys, so anything else a tool wrote can't trip the parser.
        let known: Set = ["DeviceCertificate", "HostPrivateKey", "HostCertificate", "RootPrivateKey", "RootCertificate", "SystemBUID", "HostID", "EscrowBag", "WiFiMACAddress", "UDID"]
        var pairing = pairing.filter { known.contains($0.key) }
        if !(pairing["WiFiMACAddress"] is String) { pairing["WiFiMACAddress"] = "" }
        if !(pairing["EscrowBag"] is Data) { pairing["EscrowBag"] = nil }
        if !(pairing["UDID"] is String) { pairing["UDID"] = nil }
        return pairing
    }

    func importPairingFile(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard !["p12", "pfx"].contains(url.pathExtension.lowercased()) else {
            failure = "That's a .p12 certificate, not a pairing file. Use Import Certificate (.p12) to import it."
            return
        }
        do {
            var pairing = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), options: 0, format: nil) as? [String: Any] ?? [:]
            pairing = Self.normalized(pairing)
            let keys = ["DeviceCertificate", "HostPrivateKey", "HostCertificate", "RootPrivateKey", "RootCertificate"]
            let missing = keys.filter { !(pairing[$0] is Data) } + ["SystemBUID", "HostID"].filter { !(pairing[$0] is String) }
            guard missing.isEmpty else {
                failure = "This isn't a pairing file for an iPhone (missing \(missing.joined(separator: ", "))). Make one with a tool such as idevice_pair or JitterbugPair."
                return
            }
            let data = try PropertyListSerialization.data(fromPropertyList: pairing, format: .xml, options: 0)
            guard Self.setKeychainData(data, Self.pairingAccount) else {
                failure = "Couldn't save the pairing file in the Keychain. Unlock your iPhone and try again."
                return
            }
            hasPairingFile = true
            failure = nil
        } catch {
            failure = "Couldn't import the pairing file: \(error.localizedDescription)"
        }
    }

    // MARK: Signing

    /// On opening the app: installs a newer release, or re-signs this one once its signature is five days old.
    /// At most once every six hours, so a failure doesn't loop.
    func runAutomaticIfDue() {
        guard installsUpdatesAutomatically || isAutomatic, isConfigured, !isRunning,
              (UserDefaults.standard.object(forKey: Self.attemptKey) as? Date ?? .distantPast).timeIntervalSinceNow < -6 * 60 * 60
        else { return }
        Task {
            guard let newest = try? await PadRelease.newest() else { return }
            let hasUpdate = PadRelease.installedTag.map { $0 != newest.tagName } ?? false
            if installsUpdatesAutomatically, hasUpdate {
                UserDefaults.standard.set(Date.now, forKey: Self.attemptKey)
                await install(newest, purpose: .update)
            } else if isAutomatic, PadSigning.isDue, let installedTag = PadRelease.installedTag {
                // A build with no tag has no release to sign again, and signing the newest would update it.
                UserDefaults.standard.set(Date.now, forKey: Self.attemptKey)
                guard let current = hasUpdate ? try? await PadRelease.tagged(installedTag) : newest else { return }
                await install(current, purpose: .resign)
            }
        }
    }

    /// Signs `release` with the imported certificate and installs it over this app.
    func install(_ release: PadRelease, purpose: Purpose) async {
        guard !isRunning else { return }
        guard let password = password(), let pairing = Self.keychainData(Self.pairingAccount),
              let certificate = Self.keychainData(Self.certificateAccount), let key = Self.keychainData(Self.keyAccount)
        else {
            failure = "Set up the Built-in Signer first: save your Apple ID password and import a pairing file and a .p12 certificate."
            return
        }
        isRunning = true
        self.purpose = purpose
        target = release
        failure = nil
        finished = nil
        step = .download
        defer {
            isRunning = false
            status = nil
            fraction = nil
            detail = nil
        }
        do {
            guard let source = release.ipa else { throw SignerError(message: "\(release.title) has no IPA to install.") }
            let anisette = anisette
            if anisette.urls.isEmpty { try await fetchLibrariesIfNeeded() }
            status = "Downloading \(release.title)"
            let ipa = URL.temporaryDirectory.appending(path: "SakuraCord.ipa")
            try await download(source, to: ipa)
            defer { try? FileManager.default.removeItem(at: ipa) }
            step = .signIn
            status = "Signing in to Apple"
            let request = SignerRequest(
                appleID: appleID, password: password, ipaPath: ipa.path, pairing: pairing, certificate: certificate, privateKey: key,
                libraryDir: libraries.path, stateDir: anisette.state.path, installedTeam: PadSigning.teamID,
                deviceAddress: Self.deviceAddress, anisetteURLs: anisette.urls
            )
            try await Signer.run(request) { [self] event in handle(event) }
            finished = purpose
        } catch {
            failure = PadSignerFailure.message(for: error, during: step)
        }
    }

    private func fetchLibrariesIfNeeded() async throws {
        guard !["libCoreADI.so", "libstoreservicescore.so"].allSatisfy({ FileManager.default.fileExists(atPath: libraries.appending(path: $0).path) }) else { return }
        status = "Downloading Apple's sign-in library (first run only)"
        let package = URL.temporaryDirectory.appending(path: "applemusic.apk")
        try await download(Self.anisetteSource, to: package)
        defer { try? FileManager.default.removeItem(at: package) }
        try Signer.extractLibraries(apk: package, to: libraries)
    }

    private func download(_ source: URL, to destination: URL) async throws {
        let capture = TaskCapture()
        fraction = 0
        // The async download API reports no progress, so the task's own progress is sampled.
        let sampler = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let task = capture.task.withLock({ $0 }), task.countOfBytesExpectedToReceive > 0 else { continue }
                let (done, total) = (task.countOfBytesReceived, task.countOfBytesExpectedToReceive)
                fraction = Double(done) / Double(total)
                detail = "\(done.formatted(.byteCount(style: .file))) of \(total.formatted(.byteCount(style: .file)))"
            }
        }
        defer {
            sampler.cancel()
            fraction = nil
            detail = nil
        }
        let (file, response): (URL, URLResponse)
        do {
            (file, response) = try await URLSession.shared.download(from: source, delegate: capture)
        } catch where PadSignerFailure.isTransient(error) {
            (file, response) = try await URLSession.shared.download(from: source, delegate: capture)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    /// Runs on the signer's thread, which waits here while the user answers a question.
    private nonisolated func handle(_ event: SignerEvent) -> String? {
        guard case let .twoFactor(sms, number, numbers, error) = event else {
            if case let .progress(message, _) = event {
                Task { @MainActor in
                    status = message
                    switch message {
                    case "Signing in to Apple": step = .signIn
                    case "Checking your certificate", "Registering the app", "Signing": step = .sign
                    case "Installing": step = .install
                    default: break
                    }
                }
            }
            return nil
        }
        let done = DispatchSemaphore(value: 0)
        let reply = Mutex<String?>(nil)
        Task { @MainActor in
            answer = { value in
                reply.withLock { $0 = value }
                done.signal()
            }
            askForCode(sms: sms, number: number, numbers: numbers, error: error)
        }
        done.wait()
        return reply.withLock { $0 }
    }

    func respond(_ value: String?) {
        answer?(value)
        answer = nil
    }

    /// Asks over whatever is on screen: a run can start on opening the app, away from Settings,
    /// and the signer waits until it's answered.
    private func askForCode(sms: Bool, number: String?, numbers: [SignerEvent.PhoneNumber], error: String?) {
        guard var top = UIApplication.shared.connectedScenes.lazy
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first
        else { return respond(nil) }
        while let next = top.presentedViewController { top = next }
        let prompt = sms ? "Enter the code Apple texted to \(number ?? "your phone")." : "Enter the code shown on your Apple devices."
        let alert = UIAlertController(
            title: "Verification Code", message: [error, prompt].compactMap(\.self).joined(separator: "\n"), preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "Code"
            field.keyboardType = .numberPad
            field.textContentType = .oneTimeCode
        }
        alert.addAction(UIAlertAction(title: "Submit", style: .default) { [weak alert] _ in
            self.respond(alert?.textFields?.first?.text)
        })
        if sms {
            alert.addAction(UIAlertAction(title: "Send to My Devices", style: .default) { _ in self.respond("devices") })
        }
        // Other trusted numbers, so a code can go to a phone the user has with them.
        for phone in numbers where !sms || phone.number != number {
            alert.addAction(UIAlertAction(title: "Text \(phone.number)", style: .default) { _ in self.respond("sms:\(phone.id)") })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in self.respond(nil) })
        top.present(alert, animated: true)
    }
}

/// Hands over the task behind an async download so its progress can be read.
private final class TaskCapture: NSObject, URLSessionTaskDelegate, Sendable {
    let task = Mutex<URLSessionTask?>(nil)

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        self.task.withLock { $0 = task }
    }
}

struct PadBuiltInSignerSection: View {
    @Bindable private var signer = PadBuiltInSigner.shared
    @State private var password = ""
    @State private var isImporting = false
    @State private var isImportingCertificate = false
    @State private var certificateURL: URL?
    @State private var certificatePassword = ""
    @State private var didReset = false
    @State private var customServer = ""

    /// A server that isn't in the list or on this device is one the user typed.
    private var isCustomServer: Bool {
        signer.anisetteServer != PadBuiltInSigner.onDeviceAnisette
            && !PadBuiltInSigner.publicAnisetteServers.contains { $0.1 == signer.anisetteServer }
    }

    var body: some View {
        Section {
            if signer.hasPassword {
                LabeledContent("Apple ID", value: signer.appleID)
                LabeledContent("Password", value: "Saved in Keychain")
                Button("Forget Password", role: .destructive) { signer.forgetPassword() }
            } else {
                TextField("Apple ID", text: $signer.appleID)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(.password)
                if !signer.appleID.isEmpty, !password.isEmpty {
                    Button("Save Password") {
                        signer.savePassword(password)
                        password = ""
                    }
                }
            }
            Button(signer.hasPairingFile ? "Replace Pairing File" : "Import Pairing File") { isImporting = true }
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.propertyList, .xml, .data]) { result in
                    if case let .success(url) = result { signer.importPairingFile(from: url) }
                }
            if let name = signer.certificateName {
                LabeledContent("Certificate", value: name)
                Button("Remove Certificate", role: .destructive) { signer.removeCertificate() }
            } else {
                if signer.hasPassword, signer.hasPairingFile {
                    Text("The signer now signs only with your own .p12 certificate. Import one to keep re-signing.")
                        .foregroundStyle(.orange)
                }
                Button("Import Certificate (.p12)") { isImportingCertificate = true }
                    .fileImporter(isPresented: $isImportingCertificate, allowedContentTypes: [.pkcs12]) { result in
                        if case let .success(url) = result { certificateURL = url }
                    }
            }
            Picker("Anisette Server", selection: Binding(
                get: { isCustomServer ? "" : signer.anisetteServer },
                set: { signer.anisetteServer = $0.isEmpty ? customServer : $0 }
            )) {
                ForEach(PadBuiltInSigner.publicAnisetteServers, id: \.1) { Text($0.0).tag($0.1) }
                Text("Custom").tag("")
                Text("On This Device").tag(PadBuiltInSigner.onDeviceAnisette)
            }
            if isCustomServer {
                TextField("https://anisette.example.com", text: $customServer)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onAppear { customServer = signer.anisetteServer }
                    .onChange(of: customServer) { signer.anisetteServer = customServer.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            Button(didReset ? "Sign-in Data Reset" : "Reset Sign-in Data") {
                signer.resetSignInData()
                didReset = true
            }
            .disabled(signer.isRunning || didReset)
            if signer.isConfigured {
                Label("Ready to update and re-sign", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            if let failure = signer.failure {
                Text(failure)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        } header: {
            Text("Built-in Signer (Beta)")
        } footer: {
            Text("""
            Signs SakuraCord with your Apple ID and your own Apple Development certificate, and installs it over \
            this copy. It needs a pairing file from a computer, a .p12 certificate exported with its private key from \
            the same Apple ID, and a loopback VPN app such as StosVPN switched on. Your password, pairing file, \
            certificate and key are kept only in this device's Keychain; the password is sent only to Apple.

            The anisette server gives Apple the sign-in data a Mac would. If the one you choose is down, the other \
            public servers are tried in turn. A public server sees a random device ID and your IP address, never your \
            Apple ID or password. On This Device runs Apple's own library here instead, which Apple currently refuses \
            (error -29003); its first run downloads that library from Apple.

            Reset Sign-in Data makes the next run register this phone with Apple again, and keeps your password, \
            pairing file, certificate and downloads.

            Signing is built on isideload by nab138, idevice by jkcoxson and apple-codesign-quick by Dadoum. \
            The approach follows SideStore and AltStore.
            """)
        }
        .alert("Certificate Password", isPresented: Binding(get: { certificateURL != nil }, set: { if !$0 { certificateURL = nil } })) {
            SecureField("Password", text: $certificatePassword)
            Button("Import") {
                if let certificateURL { signer.importCertificate(from: certificateURL, password: certificatePassword) }
                certificatePassword = ""
            }
            Button("Cancel", role: .cancel) { certificatePassword = "" }
        } message: {
            Text("The password the .p12 was exported with. Leave it empty if it has none.")
        }
    }
}
