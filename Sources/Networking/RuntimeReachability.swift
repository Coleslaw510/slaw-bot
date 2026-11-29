import Foundation

/// Stops the app from hammering a runtime port the phone cannot reach.
/// Two failures pause background probes; an explicit upload still tries once.
@MainActor
final class RuntimeReachability {
    private var failures = 0
    private var blockedUntil = Date.distantPast

    func allowsRequest() -> Bool {
        Date() >= blockedUntil
    }

    func succeeded() {
        failures = 0
        blockedUntil = .distantPast
    }

    func failed() {
        failures += 1
        if failures >= 2 {
            blockedUntil = Date().addingTimeInterval(75)
        }
    }
}
