// Call-mode turn checks: sending, end of utterance, mute and route changes.
// Built with `CallModeTests.swift`, which holds the fakes and the runner:
//   swiftc Sources/Call/CallState.swift Sources/Call/CallAudioPlan.swift \
//     Sources/Call/UtteranceGate.swift Sources/Call/BargeInDetector.swift \
//     Sources/Call/CallStateMachine.swift \
//     Sources/Call/CallServices.swift Sources/Call/CallCoordinator.swift \
//     Sources/Call/CallCoordinator+Turn.swift \
//     tests/swift/CallModeTests.swift tests/swift/CallModeTurnTests.swift

@MainActor func testSubmissionSendsOnce() async {
    let rig = await connectedRig()
    rig.coordinator.heard("hello there", isFinal: true)
    check("one turn queued", rig.coordinator.state.accepted == ["hello there"])
    rig.coordinator.heard("hello there", isFinal: true)
    check("duplicate final ignored", rig.coordinator.state.accepted.count == 1)
    rig.coordinator.heard("hello there again", isFinal: false)
    check("partial after submit ignored", rig.coordinator.state.accepted.count == 1)
}

@MainActor func testSameWordsWorkAgainAfterRepeatWindow() async {
    let rig = await connectedRig()
    rig.coordinator.heard("yes", isFinal: true)
    check("first yes sent", rig.coordinator.state.accepted == ["yes"])
    // A second "yes" in the same turn window is a duplicate, not a new request.
    rig.coordinator.beginListening()
    rig.clock.advance(1)
    rig.coordinator.heard("yes", isFinal: true)
    check("immediate repeat dropped", rig.coordinator.state.accepted.count == 1)
    rig.coordinator.beginListening()
    // Past the gate's own memory window too, so the same words are a new turn.
    rig.clock.advance(rig.coordinator.gateRules.memoryWindow + 1)
    rig.coordinator.heard("yes", isFinal: true)
    check("later repeat accepted", rig.coordinator.state.accepted == ["yes", "yes"])
}

@MainActor func testEmptyAndNoiseAreDropped() async {
    let rig = await connectedRig()
    rig.coordinator.heard("", isFinal: true)
    rig.coordinator.heard("   ", isFinal: true)
    rig.coordinator.heard("..", isFinal: true)
    check("empty text not sent", rig.coordinator.state.accepted.isEmpty)
    check("call still listening", rig.coordinator.state.phase == .listening)
}

@MainActor func testStablePartialEndsUtterance() async {
    let rig = await connectedRig()
    rig.coordinator.heard("turn on the lights", isFinal: false)
    check("partial does not send immediately", rig.coordinator.state.accepted.isEmpty)
    rig.clock.advance(0.5)
    rig.coordinator.tick()
    check("stable partial sends", rig.coordinator.state.accepted == ["turn on the lights"])
}

@MainActor func testSilenceTimeoutEndsUtterance() async {
    let rig = await connectedRig()
    rig.coordinator.heard("what is the weather", isFinal: false)
    rig.clock.advance(0.3)
    rig.coordinator.tick()
    check("short silence keeps listening", rig.coordinator.state.accepted.isEmpty)
    rig.clock.advance(0.7)
    rig.coordinator.tick()
    check("long silence sends", rig.coordinator.state.accepted == ["what is the weather"])
}

@MainActor func testTickerIgnoresSilenceWithoutSpeech() async {
    let rig = await connectedRig()
    rig.clock.advance(5)
    rig.coordinator.tick()
    check("silence without speech sends nothing", rig.coordinator.state.accepted.isEmpty)
}

@MainActor func testMuteAndUnmute() async {
    let rig = await connectedRig()
    rig.coordinator.toggleMute()
    check("muted phase", rig.coordinator.state.phase == .muted)
    check("mute reaches capture", rig.listener.mutes.last == true)
    for _ in 0..<20 where rig.system.muteReports.isEmpty { await Task.yield() }
    check("mute reports to CallKit", rig.system.muteReports.last?.1 == true)
    check("muted call still connected", rig.coordinator.state.isConnected)
    check("muted stops capture", rig.coordinator.state.isCapturing == false)

    rig.coordinator.toggleMute()
    check("unmuted phase", rig.coordinator.state.phase == .listening)
    check("unmute reaches capture", rig.listener.mutes.last == false)
    check("unmute resumes listening", rig.listener.starts == 2)
}

@MainActor func testMutedReplyKeepsMicrophoneOff() async {
    let rig = await connectedRig()
    rig.coordinator.toggleMute()
    let starts = rig.listener.starts
    rig.coordinator.heard("are you there", isFinal: true)
    // Muted listening never accepts speech, so drive the reply directly.
    check("muted input ignored", rig.coordinator.state.accepted.isEmpty)
    rig.coordinator.speak("I am here.")
    check("muted reply speaks", rig.speaker.spoken == ["I am here."])
    check("muted reply keeps mic closed", rig.listener.starts == starts)
    rig.speaker.finishSpeaking()
    check("muted stays muted after reply", rig.coordinator.state.phase == .muted)
}

@MainActor func testUnmuteWhileThinkingDoesNotOpenMicrophone() async {
    let rig = await connectedRig()
    rig.coordinator.heard("who are you", isFinal: true)
    check("thinking after send", rig.coordinator.state.phase == .thinking)
    rig.coordinator.toggleMute()
    let startsWhileMuted = rig.listener.starts
    rig.coordinator.toggleMute()
    check("unmute during thinking keeps mic closed", rig.listener.starts == startsWhileMuted)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    // The reply still opens capture, so barge-in keeps working.
    check("reply opens capture again", rig.listener.starts > startsWhileMuted)
    rig.speaker.finishSpeaking()
    check("listening after reply", rig.coordinator.state.phase == .listening)
}

@MainActor func testSpeechThenListenAgain() async {
    let rig = await connectedRig()
    rig.coordinator.heard("read my notes", isFinal: true)
    check("thinking after send", rig.coordinator.state.phase == .thinking)
    // Let the send task run.
    for _ in 0..<20 where rig.coordinator.state.phase == .thinking {
        await Task.yield()
    }
    check("reply spoken", rig.speaker.spoken == ["Okay."])
    check("phase speaking", rig.coordinator.state.phase == .speaking)
    check("capture reopens to hear a barge-in", rig.listener.starts == 2)

    rig.speaker.finishSpeaking()
    check("listening again after reply", rig.coordinator.state.phase == .listening)
}

@MainActor func testEchoFromSpeakerIsIgnored() async {
    let rig = await connectedRig()
    rig.coordinator.gateRules.memoryWindow = 8
    rig.coordinator.heard("what time is it", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    rig.speaker.finishSpeaking()
    // The recognizer picks up the reply from the speaker.
    rig.coordinator.heard("Okay.", isFinal: true)
    check("spoken reply not treated as input", rig.coordinator.state.accepted == ["what time is it"])
}

@MainActor func testSecondActivationKeepsTurn() async {
    let rig = await connectedRig()
    rig.coordinator.heard("check the logs", isFinal: true)
    let phase = rig.coordinator.state.phase
    // CallKit can activate again after a route change; that must not look like
    // a new call and drop the reply that is in flight.
    rig.coordinator.audioDidActivate()
    check("second activation keeps the phase", rig.coordinator.state.phase == phase)
    check("second activation does not re-send connected", rig.system.connected.count == 1)
    check("second activation does not restart listening", rig.listener.starts == 1)
}

@MainActor func testFinalResultEndsUtteranceOnce() async {
    let rig = await connectedRig()
    // The recognizer's own final signal is enough, without waiting a timer.
    rig.listener.onFinalTranscript?("make it shorter")
    check("final result sends", rig.coordinator.state.accepted == ["make it shorter"])
    rig.listener.onFinalTranscript?("make it shorter")
    check("final result not sent twice", rig.coordinator.state.accepted.count == 1)
}

@MainActor func testPartialWordsArePublished() async {
    let rig = await connectedRig()
    var changes = 0
    rig.coordinator.onChange = { changes += 1 }
    rig.coordinator.heard("what is", isFinal: false)
    check("partial publishes a change", changes > 0)
    check("partial shows on the caller screen", rig.coordinator.gate.transcript == "what is")
    check("partial is not sent", rig.coordinator.state.accepted.isEmpty)
}

@MainActor func testRouteChangeKeepsCallUp() async {
    let rig = await connectedRig()
    let picked = rig.audio.speakerPreferred.count
    rig.listener.onRouteChanged?()
    check("route change keeps the call", rig.coordinator.state.isActive)
    check("route change restarts listening", rig.listener.starts >= 2)
    check("route change re-picks the output", rig.audio.speakerPreferred.count == picked + 1)
}
