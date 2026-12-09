import SakuraSigner
import Security
import SwiftUI
import Synchronization
import UniformTypeIdentifiers

/// Re-signs and reinstalls this app from inside the app, with the user's Apple ID.
///
/// Installing over the running app goes through the device's own install service, which is only reachable
/// with a pairing file from a computer and a loopback VPN such as StosVPN.
@MainActor
@Observable
final class PadBuiltInSigner {
    enum Question: Identifiable {
        case code(sms: Bool, number: String?, numbers: [SignerEvent.PhoneNumber], error: String?)
        case certificates([SignerEvent.Certificate])

        var id: String {
            switch self {
            case .code: "code"
            case .certificates: "certificates"
            }
        }
    }

    static let shared = PadBuiltInSigner()

    private static let appleIDKey = "dev.sakuracord.signer.apple-id"
    private static let automaticKey = "dev.sakuracord.signer.automatic"
    private static let attemptKey = "dev.sakuracord.signer.last-automatic-attempt"
    private static let keychainService = "dev.sakuracord.signer"
    /// Apple Music for Android carries the only copy of Apple's anisette library that can be run outside Apple's own systems.
    private static let anisetteSource = URL(string: "https://apps.mzstatic.com/content/android-apple-music-apk/applemusic.apk")!
    /// The address StosVPN and LocalDevVPN give this device.
    private static let deviceAddress = "10.7.0.1"

    var appleID = UserDefaults.standard.string(forKey: appleIDKey) ?? "" {
        didSet { UserDefaults.standard.set(appleID, forKey: Self.appleIDKey) }
    }
    var isAutomatic = UserDefaults.standard.bool(forKey: automaticKey) {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: Self.automaticKey) }
    }
    private(set) var hasPassword = false
    private(set) var hasPairingFile = false
    private(set) var isRunning = false
    private(set) var status: String?
    private(set) var fraction = 0.0
    private(set) var failure: String?
    private(set) var question: Question?
    private var answer: (@Sendable (String?) -> Void)?

    private let directory = URL.applicationSupportDirectory.appending(path: "Signer")
    private var pairingFile: URL { directory.appending(path: "pairing.plist") }
    private var libraries: URL { directory.appending(path: "lib") }

    var isConfigured: Bool { !appleID.isEmpty && hasPassword && hasPairingFile }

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

    func importPairingFile(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: pairingFile)
            try FileManager.default.copyItem(at: url, to: pairingFile)
            hasPairingFile = true
            failure = nil
        } catch {
            failure = "Couldn't import the pairing file: \(error.localizedDescription)"
        }
    }

    // MARK: Signing

    /// Starts a run when the signature is five days old, at most once every six hours so a failure doesn't loop.
    func resignIfDue() {
        guard isAutomatic, isConfigured, !isRunning, PadSigning.isDue,
              (UserDefaults.standard.object(forKey: Self.attemptKey) as? Date ?? .distantPast).timeIntervalSinceNow < -6 * 60 * 60
        else { return }
        UserDefaults.standard.set(Date.now, forKey: Self.attemptKey)
        Task { await resign() }
    }

    func resign() async {
        guard !isRunning, let password = password() else { return }
        isRunning = true
        failure = nil
        fraction = 0
        defer {
            isRunning = false
            status = nil
        }
        do {
            try await fetchLibrariesIfNeeded()
            status = "Downloading the latest build"
            guard let source = try await PadRelease.newest()?.ipa else {
                throw SignerError(message: "The latest release has no IPA to sign.")
            }
            let ipa = URL.temporaryDirectory.appending(path: "SakuraCord.ipa")
            try await download(source, to: ipa)
            let request = SignerRequest(
                appleID: appleID, password: password, ipaPath: ipa.path, pairingFile: pairingFile.path,
                libraryDir: libraries.path, stateDir: directory.appending(path: "state").path,
                deviceAddress: Self.deviceAddress
            )
            try await Signer.run(request) { [self] event in handle(event) }
            status = "Installed"
        } catch {
            failure = error.localizedDescription
        }
    }

    private func fetchLibrariesIfNeeded() async throws {
        guard !FileManager.default.fileExists(atPath: libraries.appending(path: "libCoreADI.so").path) else { return }
        status = "Downloading Apple's sign-in library (136 MB, first run only)"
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
                if let done = capture.task.withLock({ $0?.progress.fractionCompleted }) { fraction = done }
            }
        }
        defer { sampler.cancel() }
        let (file, response) = try await URLSession.shared.download(from: source, delegate: capture)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    /// Runs on the signer's thread, which waits here while the user answers a question.
    private nonisolated func handle(_ event: SignerEvent) -> String? {
        let question: Question
        switch event {
        case let .progress(message, fraction):
            Task { @MainActor in
                status = message
                self.fraction = fraction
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
            self.question = question
        }
        done.wait()
        return reply.withLock { $0 }
    }

    func respond(_ value: String?) {
        question = nil
        answer?(value)
        answer = nil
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
    @State private var code = ""
    @State private var isImporting = false

    private var codeQuestion: Binding<Bool> {
        Binding {
            if case .code = signer.question { true } else { false }
        } set: { if !$0 { signer.respond(nil) } }
    }

    private var certificateQuestion: Binding<Bool> {
        Binding {
            if case .certificates = signer.question { true } else { false }
        } set: { if !$0 { signer.respond(nil) } }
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
            // Controls that can't be used yet stay hidden rather than greyed out.
            if signer.isRunning {
                ProgressView(value: signer.fraction) { Text(signer.status ?? "Working") }
            } else if signer.isConfigured {
                Toggle("Re-sign Automatically Every 5 Days", isOn: $signer.isAutomatic)
                Button("Re-sign Now") { Task { await signer.resign() } }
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
            Signs the latest build with your Apple ID and installs it over this one. It needs a pairing file \
            from a computer and a loopback VPN app such as StosVPN switched on. Automatic re-signing runs when \
            you open SakuraCord five or more days after it was signed. Your password is kept in this device's \
            Keychain and sent only to Apple. The first run downloads Apple's sign-in library from Apple.

            Signing is built on isideload by nab138, idevice by jkcoxson and apple-codesign-quick by Dadoum. \
            The approach follows SideStore and AltStore.
            """)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.propertyList, .xml, .data]) { result in
            if case let .success(url) = result { signer.importPairingFile(from: url) }
        }
        .alert("Verification Code", isPresented: codeQuestion, presenting: signer.question) { question in
            codeActions(for: question)
        } message: { question in
            if case let .code(sms, number, _, error) = question {
                Text([
                    error,
                    sms ? "Enter the code Apple texted to \(number ?? "your phone")." : "Enter the code shown on your Apple devices.",
                ].compactMap(\.self).joined(separator: "\n"))
            }
        }
        .confirmationDialog("Revoke a Certificate?", isPresented: certificateQuestion, titleVisibility: .visible, presenting: signer.question) { question in
            if case let .certificates(certificates) = question {
                ForEach(certificates) { certificate in
                    Button("Revoke \(certificate.machine ?? certificate.name ?? "Certificate")", role: .destructive) {
                        signer.respond(certificate.serial)
                    }
                }
            }
            Button("Cancel", role: .cancel) { signer.respond(nil) }
        } message: { _ in
            Text("Your Apple ID has reached its certificate limit. Apps signed with the certificate you revoke stop opening until they are signed again.")
        }
    }

    @ViewBuilder
    private func codeActions(for question: PadBuiltInSigner.Question) -> some View {
        TextField("Code", text: $code)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
        Button("Submit") {
            signer.respond(code)
            code = ""
        }
        if case let .code(sms, number, numbers, _) = question {
            if sms {
                Button("Send to My Devices") { signer.respond("devices") }
            }
            // Other trusted numbers, so a code can go to a phone the user has with them.
            ForEach(numbers.filter { !sms || $0.number != number }) { phone in
                Button("Text \(phone.number)") { signer.respond("sms:\(phone.id)") }
            }
        }
        Button("Cancel", role: .cancel) { signer.respond(nil) }
    }
}
