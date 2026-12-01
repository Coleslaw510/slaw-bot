// Regression checks for the call-mode "stuck on Listening" bug. Apple's
// recognition task ends by itself after one utterance; call mode must start a
// fresh task for the same open turn, and must never hang if it keeps failing.
// Built with `CallModeTests.swift`, which holds the runner and `check`.

import Foundation

@MainActor func testRecognizerEndRestartsCallTurn() {
    var rules = RecognitionRestart()
    rules.beginTurn()
    let now = Date()
    // A normal silence endpoint: no words, no error, still in the turn.
    check(
        "silence endpoint restarts",
        rules.next(heard: false, failed: false, at: now) == .restart(dropOnDevice: false)
    )
    // A later endpoint, well past the loop window, restarts again.
    check(
        "slow restart keeps restarting",
        rules.next(heard: false, failed: false, at: now.addingTimeInterval(30)) == .restart(dropOnDevice: false)
    )
}

@MainActor func testRecognizerEndAfterWordsRestartsAndKeepsOnDevice() {
    var rules = RecognitionRestart()
    rules.beginTurn()
    rules.heardWords()
    check(
        "end after words restarts on device",
        rules.next(heard: true, failed: false, at: Date()) == .restart(dropOnDevice: false)
    )
    check("words keep the on-device model", rules.preferOnDevice)
}

@MainActor func testOnDeviceFailureWithoutWordsFallsBackOnce() {
    var rules = RecognitionRestart()
    rules.beginTurn()
    let start = Date()
    // First on-device failure with no text: retry through the service model.
    check(
        "first on-device failure drops the requirement",
        rules.next(heard: false, failed: true, at: start) == .restart(dropOnDevice: true)
    )
    check("on-device is no longer preferred", rules.preferOnDevice == false)
    // A second failure must not keep toggling anything.
    check(
        "second failure keeps the service model",
        rules.next(heard: false, failed: true, at: start.addingTimeInterval(1)) == .restart(dropOnDevice: false)
    )
}

@MainActor func testHotFailureLoopFailsTheTurn() {
    var rules = RecognitionRestart()
    rules.beginTurn()
    let start = Date()
    var decisions: [RecognitionRestart.Decision] = []
    // Endings far faster than any real silence, with no words between them.
    // The first ending has no previous restart, so it does not count.
    for step in 0...RecognitionRestart.maxFastRestarts {
        let at = start.addingTimeInterval(Double(step) * 0.01)
        decisions.append(rules.next(heard: false, failed: true, at: at))
    }
    check("hot loop eventually fails the turn", decisions.last == .fail)
    check(
        "hot loop restarts first",
        decisions.first == .restart(dropOnDevice: true)
    )
}

@MainActor func testWordsResetTheHotLoopGuard() {
    var rules = RecognitionRestart()
    rules.beginTurn()
    let start = Date()
    for step in 0..<(RecognitionRestart.maxFastRestarts - 1) {
        _ = rules.next(heard: false, failed: true, at: start.addingTimeInterval(Double(step) * 0.01))
    }
    // Real words arrive, so the recognizer clearly works.
    rules.heardWords()
    let afterWords = start.addingTimeInterval(1)
    check(
        "words clear the fast-restart count",
        rules.next(heard: true, failed: false, at: afterWords) == .restart(dropOnDevice: false)
    )
    check(
        "turn does not fail right after a good utterance",
        rules.next(heard: false, failed: true, at: afterWords.addingTimeInterval(1))
            != .fail
    )
}

@MainActor func testBeginTurnRestoresOnDevice() {
    var rules = RecognitionRestart()
    rules.beginTurn()
    _ = rules.next(heard: false, failed: true, at: Date())
    check("fallback cleared the model", rules.preferOnDevice == false)
    rules.beginTurn()
    check("new turn prefers on-device again", rules.preferOnDevice)
    check("new turn clears the counter", rules.fastRestarts == 0)
}
