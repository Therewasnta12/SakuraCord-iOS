import Foundation
import SakuraSigner

/// Turns whatever stopped an update or re-sign into what happened and what to do about it. The signer's own
/// messages are already written that way; anything else (a network error, a damaged file) is explained here
/// by the stage it came from, because the system's wording says neither.
enum PadSignerFailure {
    static func message(for error: Error, during step: PadBuiltInSigner.Step) -> String {
        if error is SignerError { return error.localizedDescription }
        if let url = error as? URLError { return network(url, during: step) }
        if error is DecodingError || (error as? CocoaError)?.isReadCorruption == true {
            switch step {
            case .download: return "GitHub sent an update file SakuraCord couldn't read. Try again in a few minutes."
            case .signIn: return "A saved signing file is damaged. Import your pairing file again in Built-in Signer, then try again."
            case .sign, .install: return "Something in the update couldn't be read. Try again, and if it keeps happening use Reset Sign-in Data."
            }
        }
        return "\(step.failureTitle): \(error.localizedDescription)"
    }

    private static func network(_ error: URLError, during step: PadBuiltInSigner.Step) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "No connection while \(step.failureTitle.lowercased()). Check your internet and, for installing, that your loopback VPN is on."
        case .badServerResponse:
            return "GitHub didn't send the update file. Try again in a few minutes."
        default:
            return "\(step.failureTitle): \(error.localizedDescription)"
        }
    }

    /// Network drops are worth one more attempt before reporting; a refusal from the server is not.
    static func isTransient(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.networkConnectionLost, .timedOut, .notConnectedToInternet, .cannotConnectToHost].contains(code)
    }
}

private extension CocoaError {
    var isReadCorruption: Bool {
        [.propertyListReadCorrupt, .fileReadCorruptFile, .coderReadCorrupt, .propertyListReadUnknownVersion].contains(code)
    }
}

private extension PadBuiltInSigner.Step {
    var failureTitle: String {
        switch self {
        case .download: "Couldn't download the update"
        case .signIn: "Couldn't sign in to Apple"
        case .sign: "Couldn't sign the update"
        case .install: "Couldn't install the update"
        }
    }
}
