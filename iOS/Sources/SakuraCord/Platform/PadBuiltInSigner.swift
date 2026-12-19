import SakuraSigner
import Security
import SwiftUI
import UIKit
import Synchronization
import UniformTypeIdentifiers

/// Re-signs and reinstalls this app from inside the app, with the user's Apple ID.
///
/// Installing over the running app goes through the device's own install service, which is only reachable
/// with a pairing file from a computer and a loopback VPN such as StosVPN.
@MainActor
@Observable
final class PadBuiltInSigner {
    enum Question {
        case code(sms: Bool, number: String?, numbers: [SignerEvent.PhoneNumber], error: String?)
        case certificates([SignerEvent.Certificate])
    }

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
    private static let publicAnisetteKey = "dev.sakuracord.signer.public-anisette"
    private static let certificateNameKey = "dev.sakuracord.signer.certificate-name"
    private static let attemptKey = "dev.sakuracord.signer.last-automatic-attempt"
    private static let keychainService = "dev.sakuracord.signer"
    /// Apple Music for Android carries the only copy of Apple's anisette library that can be run outside Apple's own systems.
    private static let anisetteSource = URL(string: "https://apps.mzstatic.com/content/android-apple-music-apk/applemusic.apk")!
    /// SideStore's server, which Apple accepts; see `usesPublicAnisette`.
    private static let publicAnisetteURL = "https://ani.sidestore.io"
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
    /// Apple refuses the registration the signer's own anisette server makes, so this sends that step to a public
    /// server instead, as SideStore does. It sees a random device ID and this device's address, never the Apple ID
    /// or password. On unless the reader turned it off.
    var usesPublicAnisette = UserDefaults.standard.object(forKey: publicAnisetteKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(usesPublicAnisette, forKey: Self.publicAnisetteKey) }
    }
    var installsUpdatesAutomatically = UserDefaults.standard.bool(forKey: autoUpdateKey) {
        didSet { UserDefaults.standard.set(installsUpdatesAutomatically, forKey: Self.autoUpdateKey) }
    }
    private(set) var hasPassword = false
    private(set) var hasPairingFile = false
    /// The subject of the imported .p12 certificate; nil signs with a certificate requested from Apple.
    private(set) var certificateName = UserDefaults.standard.string(forKey: certificateNameKey)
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
    private var pairingFile: URL { directory.appending(path: "pairing.plist") }
    private var identityDirectory: URL { directory.appending(path: "identity") }
    private var libraries: URL { directory.appending(path: "lib") }

    var isConfigured: Bool { !appleID.isEmpty && hasPassword && hasPairingFile }

    var automaticSummary: String {
        if installsUpdatesAutomatically { "On" } else if isAutomatic { "Re-sign Only" } else { "Off" }
    }

    private init() {
        hasPairingFile = FileManager.default.fileExists(atPath: pairingFile.path)
        hasPassword = password() != nil
    }

    // MARK: Credentials

    private var passwordQuery: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: Self.keychainService, kSecAttrAccount: appleID]
    }

    private func password() -> String? {
        var item: CFTypeRef?
        let query = passwordQuery.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func savePassword(_ password: String) {
        SecItemDelete(passwordQuery as CFDictionary)
        let item = passwordQuery.merging([
            kSecValueData: Data(password.utf8),
            // Not synced, not in backups, and unreadable while the device is locked.
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]) { $1 }
        hasPassword = SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func forgetPassword() {
        SecItemDelete(passwordQuery as CFDictionary)
        hasPassword = false
    }

    /// Reads the certificate and RSA key out of a .p12 for the signer to use in place of one requested from Apple.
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
            try FileManager.default.createDirectory(at: identityDirectory, withIntermediateDirectories: true)
            try (SecCertificateCopyData(certificate) as Data).write(to: identityDirectory.appending(path: "certificate.der"))
            try keyData.write(to: identityDirectory.appending(path: "key.der"))
            certificateName = SecCertificateCopySubjectSummary(certificate) as String? ?? "Certificate"
            UserDefaults.standard.set(certificateName, forKey: Self.certificateNameKey)
            failure = nil
        } catch {
            failure = "Couldn't import the certificate: \(error.localizedDescription)"
        }
    }

    func removeCertificate() {
        try? FileManager.default.removeItem(at: identityDirectory)
        UserDefaults.standard.removeObject(forKey: Self.certificateNameKey)
        certificateName = nil
    }

    /// Forgets the device registration Apple was sent, so the next run registers this phone afresh. A rejected
    /// registration is otherwise sent again every time. The libraries, password and pairing file are kept.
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

    /// A file imported before the importer did this would still be refused by the signer.
    private func repairPairingFile() throws {
        guard let stored = try PropertyListSerialization.propertyList(from: Data(contentsOf: pairingFile), options: 0, format: nil) as? [String: Any] else { return }
        let fixed = Self.normalized(stored)
        guard NSDictionary(dictionary: fixed) != NSDictionary(dictionary: stored) else { return }
        try PropertyListSerialization.data(fromPropertyList: fixed, format: .xml, options: 0).write(to: pairingFile)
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
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: pairing, format: .xml, options: 0).write(to: pairingFile)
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
                let current = hasUpdate ? try? await PadRelease.tagged(installedTag) : newest
                await install(current ?? newest, purpose: .resign)
            }
        }
    }

    /// Signs `release` with the Apple ID and installs it over this app.
    func install(_ release: PadRelease, purpose: Purpose) async {
        guard !isRunning, let password = password() else { return }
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
            if !usesPublicAnisette { try await fetchLibrariesIfNeeded() }
            status = "Downloading \(release.title)"
            let ipa = URL.temporaryDirectory.appending(path: "SakuraCord.ipa")
            try await download(source, to: ipa)
            defer { try? FileManager.default.removeItem(at: ipa) }
            step = .signIn
            status = "Signing in to Apple"
            // Only tidies the file; if it can't be read, the signer explains what is wrong with it.
            try? repairPairingFile()
            let request = SignerRequest(
                appleID: appleID, password: password, ipaPath: ipa.path, pairingFile: pairingFile.path,
                libraryDir: libraries.path, stateDir: directory.appending(path: "state").path,
                deviceAddress: Self.deviceAddress, anisetteURL: usesPublicAnisette ? Self.publicAnisetteURL : nil,
                identityDir: certificateName == nil ? nil : identityDirectory.path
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
        let question: Question
        switch event {
        case let .progress(message, _):
            Task { @MainActor in
                status = message
                switch message {
                case "Starting the anisette server", "Signing in to Apple": step = .signIn
                case "Getting a certificate", "Registering the app", "Signing": step = .sign
                case "Installing": step = .install
                default: break
                }
            }
            return nil
        case let .twoFactor(sms, number, numbers, error): question = .code(sms: sms, number: number, numbers: numbers, error: error)
        case let .certificates(certificates): question = .certificates(certificates)
        }
        let done = DispatchSemaphore(value: 0)
        let reply = Mutex<String?>(nil)
        Task { @MainActor in
            answer = { value in
                reply.withLock { $0 = value }
                done.signal()
            }
            present(question)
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
    private func present(_ question: Question) {
        guard var top = UIApplication.shared.connectedScenes.lazy
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first
        else { return respond(nil) }
        while let next = top.presentedViewController { top = next }
        let alert: UIAlertController
        switch question {
        case let .code(sms, number, numbers, error):
            let prompt = sms ? "Enter the code Apple texted to \(number ?? "your phone")." : "Enter the code shown on your Apple devices."
            alert = UIAlertController(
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
        case let .certificates(certificates):
            alert = UIAlertController(
                title: "Revoke a Certificate?",
                message: "Your Apple ID has reached its certificate limit. Apps signed with the certificate you revoke stop opening until they are signed again.",
                preferredStyle: .alert
            )
            for certificate in certificates {
                let name = certificate.machine ?? certificate.name ?? "Certificate"
                alert.addAction(UIAlertAction(title: "Revoke \(name)", style: .destructive) { _ in self.respond(certificate.serial) })
            }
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
                Button("Import Certificate (.p12)") { isImportingCertificate = true }
                    .fileImporter(isPresented: $isImportingCertificate, allowedContentTypes: [.pkcs12, .data]) { result in
                        if case let .success(url) = result { certificateURL = url }
                    }
            }
            Toggle("Use Public Anisette Server", isOn: $signer.usesPublicAnisette)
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
            Signs SakuraCord with your Apple ID and installs it over this copy. \
            It needs a pairing file from a computer and a loopback VPN app such as StosVPN switched on. Your \
            password is kept in this device's Keychain and sent only to Apple. The first run downloads Apple's \
            sign-in library from Apple.

            Apple currently refuses the sign-in registration the built-in signer makes on this device (error -29003). \
            Use Public Anisette Server, on by default as in SideStore, sends that one step to SideStore's server, which \
            sees a random device ID and your IP address, never your Apple ID or password.

            Import Certificate signs with your own iOS Development certificate from a .p12 (exported with its \
            private key, from a certificate on the same Apple ID) instead of asking Apple for one. The key stays \
            on this device.

            Reset Sign-in Data makes the next run register this phone with Apple again, and keeps your password, \
            pairing file and downloads. It doesn't help with error -29003.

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
