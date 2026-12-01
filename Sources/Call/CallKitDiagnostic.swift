import Foundation

/// The CallKit transaction errors as plain values.
///
/// CallKit refuses a `CXTransaction` with
/// `com.apple.CallKit.error.requesttransaction` plus a numeric code. The number
/// alone tells nobody anything, and the localized description ("The operation
/// couldn't be completed") hides the cause. So the app maps the code to a name
/// for the log and a sentence for the screen.
enum CallKitTransactionDiagnostic {
    /// `CXErrorDomainRequestTransaction`.
    static let domain = "com.apple.CallKit.error.requesttransaction"

    /// Mirrors `CXErrorCodeRequestTransactionError.Code`, kept here so the
    /// mapping is testable off-device.
    enum Code: Int, CaseIterable {
        case unknown = 0
        case unentitled = 1
        case unknownCallProvider = 2
        case emptyTransaction = 3
        case unknownCallUUID = 4
        case callUUIDAlreadyExists = 5
        case invalidAction = 6
        case maximumCallGroupsReached = 7

        var name: String {
            switch self {
            case .unknown: return "unknown"
            case .unentitled: return "unentitled"
            case .unknownCallProvider: return "unknownCallProvider"
            case .emptyTransaction: return "emptyTransaction"
            case .unknownCallUUID: return "unknownCallUUID"
            case .callUUIDAlreadyExists: return "callUUIDAlreadyExists"
            case .invalidAction: return "invalidAction"
            case .maximumCallGroupsReached: return "maximumCallGroupsReached"
            }
        }

        /// What the user can do, in one sentence.
        var detail: String {
            switch self {
            case .unentitled:
                // Code 1. Apple documents a missing `voip` value in
                // UIBackgroundModes as the common cause, so this is a build
                // problem, not something the user can fix in Settings.
                return "This app is not allowed to start a call. Update to the latest build."
            case .unknownCallProvider:
                return "Call audio is not ready. Try again."
            case .emptyTransaction, .invalidAction:
                return "The call request was not valid. Try again."
            case .unknownCallUUID, .callUUIDAlreadyExists:
                return "That call was already started or ended. Try again."
            case .maximumCallGroupsReached:
                return "Too many calls are open. End the other call and try again."
            case .unknown:
                return "CallKit could not start the call."
            }
        }
    }

    static func code(for rawValue: Int) -> Code? { Code(rawValue: rawValue) }

    /// True for the one code that means a packaging problem.
    static func isUnentitled(domain: String, code: Int) -> Bool {
        domain == Self.domain && Code(rawValue: code) == .unentitled
    }

    /// The sentence shown on the call screen. The numeric code stays in it so
    /// a report from the device can be matched to the log.
    static func message(domain: String, code: Int) -> String {
        guard domain == Self.domain else {
            return "CallKit could not start the call. (\(domain) code \(code).)"
        }
        let detail = Self.code(for: code)?.detail ?? "CallKit could not start the call."
        return "\(detail) (CallKit code \(code).)"
    }
}

/// A refused CallKit request, carrying the sentence the screen should show.
struct CallKitFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Turns a CallKit `NSError` into log text and into the error the coordinator
/// sees. Foundation only, so the mapping is checked off-device.
enum CallKitErrorReport {
    /// The complete NSError in one line, for the device log. Includes the
    /// request-transaction code name and the underlying error.
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        var parts = [
            "domain=\(ns.domain)",
            "code=\(ns.code)",
            "description=\(ns.localizedDescription)"
        ]
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("underlying=\(underlying.domain)/\(underlying.code): \(underlying.localizedDescription)")
        }
        if let detail = ns.localizedFailureReason {
            parts.append("reason=\(detail)")
        }
        var text = "CallKit error: " + parts.joined(separator: "; ")
        if ns.domain == CallKitTransactionDiagnostic.domain,
           let code = CallKitTransactionDiagnostic.code(for: ns.code) {
            text += "; meaning=\(code.name)"
        }
        return text
    }

    /// The error to hand the coordinator. CallKit codes become a sentence the
    /// screen shows; anything else keeps its own description.
    static func failure(for error: Error) -> Error {
        let ns = error as NSError
        guard ns.domain == CallKitTransactionDiagnostic.domain else { return error }
        return CallKitFailure(
            message: CallKitTransactionDiagnostic.message(domain: ns.domain, code: ns.code)
        )
    }
}
