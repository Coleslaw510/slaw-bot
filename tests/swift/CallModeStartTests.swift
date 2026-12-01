// Call-mode start checks: transaction errors, single start, connect ordering,
// failure cleanup and the fresh-UUID retry. Built with `CallModeTests.swift`,
// which holds the fakes and the runner.
//
// These cover the physical-device failure the bug report described: CallKit
// refusing the start transaction with requesttransaction error 1 and leaving a
// dead call screen behind.

import Foundation

@MainActor func testRefusedTransactionEndsCall() async {
    let rig = Rig()
    rig.system.startError = TestFailure.refused
    let started = await rig.coordinator.start()
    check("refused start returns false", started == false)
    check("refused start ends call", rig.coordinator.state.phase == .ended)
    check("refused start shows retryable reason", rig.coordinator.state.endReason?.offersRetry == true)
    check("refused start releases audio", rig.audio.restoreCount == 1)
    check("refused start stops capture", rig.listener.endCalls == 1)
    check("refused start reports end", rig.system.ended.count == 1)
    check("refused start tells CallKit to release", rig.system.released >= 1)
    check("refused start clears the call id", rig.coordinator.state.callID == nil)
}

@MainActor func testUnentitledMessageNamesTheCode() {
    let message = CallKitTransactionDiagnostic.message(
        domain: CallKitTransactionDiagnostic.domain,
        code: 1
    )
    check("unentitled maps to a build hint", message.contains("latest build"))
    check("unentitled keeps the numeric code", message.contains("code 1"))
}

@MainActor func testTransactionCodeTable() {
    check("code 1 is unentitled", CallKitTransactionDiagnostic.code(for: 1) == .unentitled)
    check("code 0 is unknown", CallKitTransactionDiagnostic.code(for: 0) == .unknown)
    check("code 5 is a duplicate uuid", CallKitTransactionDiagnostic.code(for: 5) == .callUUIDAlreadyExists)
    check("code 7 is too many groups", CallKitTransactionDiagnostic.code(for: 7) == .maximumCallGroupsReached)
    check("code 3 is empty", CallKitTransactionDiagnostic.code(for: 3) == .emptyTransaction)
    check("unknown code is nil", CallKitTransactionDiagnostic.code(for: 99) == nil)
}

@MainActor func testUnentitledDetection() {
    check(
        "request transaction unentitled is spotted",
        CallKitTransactionDiagnostic.isUnentitled(domain: CallKitTransactionDiagnostic.domain, code: 1)
    )
    check(
        "another code is not unentitled",
        CallKitTransactionDiagnostic.isUnentitled(domain: CallKitTransactionDiagnostic.domain, code: 2) == false
    )
    check(
        "another domain is not unentitled",
        CallKitTransactionDiagnostic.isUnentitled(domain: "NSCocoaErrorDomain", code: 1) == false
    )
}

@MainActor func testErrorReportKeepsDomainCodeAndUnderlying() {
    let underlying = NSError(domain: "InnerDomain", code: 42, userInfo: nil)
    let error = NSError(
        domain: CallKitTransactionDiagnostic.domain,
        code: 1,
        userInfo: [
            NSLocalizedDescriptionKey: "The operation couldn't be completed.",
            NSUnderlyingErrorKey: underlying
        ]
    )
    let text = CallKitErrorReport.describe(error)
    check("report keeps the domain", text.contains(CallKitTransactionDiagnostic.domain))
    check("report keeps the code", text.contains("code=1"))
    check("report names the meaning", text.contains("unentitled"))
    check("report keeps the underlying error", text.contains("InnerDomain/42"))
}

@MainActor func testErrorReportFailureText() {
    let error = NSError(domain: CallKitTransactionDiagnostic.domain, code: 1, userInfo: nil)
    let mapped = CallKitErrorReport.failure(for: error)
    check("callkit failure is localized", (mapped as? LocalizedError)?.errorDescription != nil)
    check(
        "callkit failure mentions the code",
        mapped.localizedDescription.contains("CallKit code 1")
    )
    let other = NSError(domain: "NSCocoaErrorDomain", code: 7, userInfo: nil)
    check(
        "non-callkit error passes through",
        (CallKitErrorReport.failure(for: other) as NSError).domain == "NSCocoaErrorDomain"
    )
}

@MainActor func testSecondStartWhileActiveIsIgnored() async {
    let rig = Rig()
    _ = await rig.coordinator.start()
    let first = rig.system.started
    let ignored = await rig.coordinator.start()
    check("second start is refused", ignored == false)
    check("second start asks CallKit only once", rig.system.started == first)
}

@MainActor func testStartUsesAFreshUUID() async {
    let rig = Rig()
    _ = await rig.coordinator.start()
    rig.coordinator.audioDidActivate()
    rig.coordinator.end(.userHangUp)
    rig.coordinator.reset()
    _ = await rig.coordinator.start()
    check("two starts make two CallKit calls", rig.system.started.count == 2)
    check("each start has its own uuid", rig.system.started[0] != rig.system.started[1])
}

@MainActor func testConnectedOnlyAfterCaptureStarts() async {
    let rig = Rig()
    _ = await rig.coordinator.start()
    check("nothing connected before activation", rig.system.connected.isEmpty)
    rig.listener.failNextStart = true
    rig.coordinator.audioDidActivate()
    check("capture failure sends no connected report", rig.system.connected.isEmpty)
    check("capture failure ends call", rig.coordinator.state.phase == .ended)
    check("capture failure releases CallKit", rig.system.released >= 1)
}

@MainActor func testConnectedAfterCapture() async {
    let rig = Rig()
    _ = await rig.coordinator.start()
    rig.coordinator.audioDidActivate()
    check("capture started before connected", rig.listener.starts == 1)
    check("connected reported after capture", rig.system.connected.count == 1)
    check("call id kept while active", rig.coordinator.state.callID != nil)
}

@MainActor func testRetryAfterFailureStartsFresh() async {
    let rig = Rig()
    rig.system.startError = TestFailure.refused
    _ = await rig.coordinator.start()
    rig.system.startError = nil
    rig.coordinator.reset()
    let restarted = await rig.coordinator.start()
    check("retry starts again", restarted)
    check("retry made a second CallKit call", rig.system.started.count == 1)
    rig.coordinator.audioDidActivate()
    check("retry connects", rig.system.connected.count == 1)
}

@MainActor func testEndReleasesSystemState() async {
    let rig = await connectedRig()
    rig.coordinator.end(.interrupted)
    check("end tells CallKit to release", rig.system.released >= 1)
    check("end clears the call id", rig.coordinator.state.callID == nil)
}
