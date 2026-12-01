// Standalone checks for call mode. They need only Foundation, so they run on
// Linux:
//   swiftc Sources/Call/CallState.swift Sources/Call/CallAudioPlan.swift \
//     Sources/Call/UtteranceGate.swift Sources/Call/BargeInDetector.swift \
//     Sources/Call/CallStateMachine.swift Sources/Call/CallKitDiagnostic.swift \
//     Sources/Call/CallServices.swift Sources/Call/CallCoordinator.swift \
//     Sources/Call/CallCoordinator+Turn.swift Sources/Call/CallCoordinator+End.swift \
//     Sources/Voice/RecognitionRestart.swift \
//     tests/swift/CallModeTests.swift tests/swift/CallModeTurnTests.swift \
//     tests/swift/CallModeLifecycleTests.swift tests/swift/CallModeStartTests.swift \
//     tests/swift/RecognitionRestartTests.swift
// This file holds the fakes, the rig, the start/stop checks and the runner.
// The iOS-only files (CallKit, AVFoundation) are not part of this build.

import Foundation

// MARK: - Fakes

struct TestFailure: LocalizedError {
    static let refused = TestFailure()
    var errorDescription: String? { "test refusal" }
}

final class FakeSystem: CallSystemReporting {
    var started: [UUID] = []
    var connected: [UUID] = []
    var ended: [UUID] = []
    var muteReports: [(UUID, Bool)] = []
    var released = 0
    var startError: Error?

    func startOutgoingCall(id: UUID, handle: String) async throws {
        if let startError { throw startError }
        started.append(id)
    }

    func reportConnected(id: UUID) { connected.append(id) }
    func reportEnded(id: UUID) { ended.append(id) }
    func requestEnd(id: UUID) { ended.append(id) }
    func reportMuted(id: UUID, muted: Bool) async { muteReports.append((id, muted)) }
    func forgetFinishedCall() { released += 1 }
}

final class FakeAudio: CallAudioSessioning {
    var activateCount = 0
    var restoreCount = 0
    var speakerPreferred: [Bool] = []
    var failActivate = false
    var hasExternalRoute = false

    func activateForCall() throws {
        if failActivate { throw TestFailure.refused }
        activateCount += 1
    }

    func restoreAfterCall() { restoreCount += 1 }
    func preferSpeaker(_ speaker: Bool) { speakerPreferred.append(speaker) }
}

final class FakeListener: CallListening {
    var onTranscript: ((String) -> Void)?
    var onFinalTranscript: ((String) -> Void)?
    var onInterrupted: (() -> Void)?
    var onRouteChanged: (() -> Void)?
    var starts = 0
    var stops = 0
    var mutes: [Bool] = []
    var endCalls = 0
    var failNextStart = false

    func startTurn() throws {
        if failNextStart {
            failNextStart = false
            throw TestFailure.refused
        }
        starts += 1
    }

    func stopTurn() { stops += 1 }
    func setMuted(_ muted: Bool) { mutes.append(muted) }
    func endCall() { endCalls += 1 }
}

final class FakeSpeaker: CallSpeaking {
    var isSpeaking = false
    private var finish: (() -> Void)?
    private(set) var spoken: [String] = []
    private(set) var stops = 0

    func speak(_ text: String, then: @escaping () -> Void) {
        spoken.append(text)
        finish = then
        isSpeaking = true
    }

    func stop() {
        stops += 1
        isSpeaking = false
        finish = nil
    }

    /// Simulates the synthesizer reaching the end of the utterance.
    func finishSpeaking() {
        let callback = finish
        finish = nil
        isSpeaking = false
        callback?()
    }
}

final class FakeTalker: CallTranscribing, @unchecked Sendable {
    var reply = "Okay."
    var error: Error?
    private(set) var asked: [String] = []

    func ask(_ text: String) async throws -> String {
        asked.append(text)
        if let error { throw error }
        return reply
    }
}

// MARK: - Harness

var failures = 0

func check(_ name: String, _ condition: Bool) {
    if condition {
        print("ok   \(name)")
    } else {
        print("FAIL \(name)")
        failures += 1
    }
}

/// Controllable clock so silence windows can be tested without sleeping.
final class FakeClock {
    var current = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { current = current.addingTimeInterval(seconds) }
}

@MainActor
struct Rig {
    let system = FakeSystem()
    let audio = FakeAudio()
    let listener = FakeListener()
    let speaker = FakeSpeaker()
    let talker = FakeTalker()
    let clock = FakeClock()
    let coordinator: CallCoordinator

    init() {
        let system = self.system
        let audio = self.audio
        let listener = self.listener
        let speaker = self.speaker
        let talker = self.talker
        let clock = self.clock
        coordinator = CallCoordinator(
            system: system,
            audio: audio,
            listener: listener,
            speaker: speaker,
            talker: { talker },
            permissions: { CallPermissionResult.granted },
            now: { clock.current }
        )
    }
}

/// Starts a call and moves it to a connected, listening state.
@MainActor
func connectedRig() async -> Rig {
    let rig = Rig()
    _ = await rig.coordinator.start()
    rig.coordinator.audioDidActivate()
    return rig
}

// MARK: - Runner

@MainActor
@main
struct CallModeTests {
    static func main() async {
        await testCallStartsAndConnects()
        await testAudioFailureEndsCall()
        await testPermissionDeniedNeverStarts()
        await testSpeechPermissionDenied()
        await testSubmissionSendsOnce()
        await testSameWordsWorkAgainAfterRepeatWindow()
        await testEmptyAndNoiseAreDropped()
        await testStablePartialEndsUtterance()
        await testSilenceTimeoutEndsUtterance()
        await testTickerIgnoresSilenceWithoutSpeech()
        await testMuteAndUnmute()
        await testMutedReplyKeepsMicrophoneOff()
        await testUnmuteWhileThinkingDoesNotOpenMicrophone()
        await testSpeechThenListenAgain()
        await testBargeInStopsSpeech()
        await testBargeInIgnoresEchoOfReply()
        await testBargeInIgnoresSpeechBeforeArmDelay()
        await testBargeInWithStableSpeech()
        await testMuteDuringSpeechStopsReply()
        await testEndClearsBargeInWatch()
        await testEchoFromSpeakerIsIgnored()
        await testBackendFailureKeepsTranscript()
        await testHangUpCleansUp()
        await testEndIsIdempotent()
        await testSystemMuteAndEnd()
        await testInterruptionEndsCall()
        await testListeningInterruptionKeepsWords()
        await testSecondActivationKeepsTurn()
        await testFinalResultEndsUtteranceOnce()
        await testPartialWordsArePublished()
        await testRouteChangeKeepsCallUp()
        await testRouteChangeDuringSpeechStopsReply()
        await testCaptureFailureEndsCall()
        await testResetReturnsToIdle()
        await testRefusedTransactionEndsCall()
        testUnentitledMessageNamesTheCode()
        testTransactionCodeTable()
        testUnentitledDetection()
        testErrorReportKeepsDomainCodeAndUnderlying()
        testErrorReportFailureText()
        await testSecondStartWhileActiveIsIgnored()
        await testStartUsesAFreshUUID()
        await testConnectedOnlyAfterCaptureStarts()
        await testConnectedAfterCapture()
        await testRetryAfterFailureStartsFresh()
        await testEndReleasesSystemState()
        testRecognizerEndRestartsCallTurn()
        testRecognizerEndAfterWordsRestartsAndKeepsOnDevice()
        testOnDeviceFailureWithoutWordsFallsBackOnce()
        testHotFailureLoopFailsTheTurn()
        testWordsResetTheHotLoopGuard()
        testBeginTurnRestoresOnDevice()
        testDurationFormat()
        testAudioPlan()
        if failures > 0 {
            print("\n\(failures) check(s) failed")
            exit(1)
        }
        print("\nall call mode checks passed")
    }
}
