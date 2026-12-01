// Call-mode lifecycle checks: barge-in, interruptions, failures and cleanup.
// Built with `CallModeTests.swift`, which holds the fakes and the runner.

@MainActor func testCallStartsAndConnects() async {
    let rig = Rig()
    let started = await rig.coordinator.start()
    check("start accepted", started)
    check("CallKit start requested", rig.system.started.count == 1)
    check("phase is connecting", rig.coordinator.state.phase == .connecting)
    check("not connected before audio", rig.system.connected.isEmpty)

    rig.coordinator.audioDidActivate()
    check("audio configured", rig.audio.activateCount == 1)
    check("CallKit told connected after setup", rig.system.connected.count == 1)
    check("phase is listening", rig.coordinator.state.phase == .listening)
    check("capture started", rig.listener.starts == 1)
    check("speaker route preferred", rig.audio.speakerPreferred == [true])
}

@MainActor func testAudioFailureEndsCall() async {
    let rig = Rig()
    rig.audio.failActivate = true
    _ = await rig.coordinator.start()
    rig.coordinator.audioDidActivate()
    check("audio failure ends call", rig.coordinator.state.phase == .ended)
    check("audio failure reason", rig.coordinator.state.endReason?.offersRetry == true)
    check("audio failure cleans up", rig.listener.endCalls == 1)
    check("audio failure reports end", rig.system.ended.count == 1)
}

@MainActor func testPermissionDeniedNeverStarts() async {
    let system = FakeSystem()
    let audio = FakeAudio()
    let listener = FakeListener()
    let speaker = FakeSpeaker()
    let clock = FakeClock()
    let coordinator = CallCoordinator(
        system: system, audio: audio, listener: listener, speaker: speaker,
        talker: { FakeTalker() },
        permissions: { CallPermissionResult(microphoneGranted: false, speechGranted: true) },
        now: { clock.current }
    )
    let started = await coordinator.start()
    check("denied call does not start", started == false)
    check("denied call never reaches CallKit", system.started.isEmpty)
    check("denied reason is microphone", coordinator.state.endReason == .microphoneDenied)
    check("denied reason offers settings", coordinator.state.endReason?.needsSettings == true)
}

@MainActor func testSpeechPermissionDenied() async {
    let clock = FakeClock()
    let coordinator = CallCoordinator(
        system: FakeSystem(), audio: FakeAudio(), listener: FakeListener(), speaker: FakeSpeaker(),
        talker: { FakeTalker() },
        permissions: { CallPermissionResult(microphoneGranted: true, speechGranted: false) },
        now: { clock.current }
    )
    _ = await coordinator.start()
    check("speech denial reported", coordinator.state.endReason == .speechDenied)
}

@MainActor func testBargeInIgnoresEchoOfReply() async {
    let rig = await connectedRig()
    rig.coordinator.heard("tell me the plan", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    // The speaker leaks Slaw's own words back into the microphone.
    rig.coordinator.heard("Okay.", isFinal: true)
    rig.clock.advance(1.0)
    rig.coordinator.tick()
    check("echo does not barge in", rig.coordinator.state.phase == .speaking)
    check("echo keeps one utterance", rig.coordinator.state.accepted == ["tell me the plan"])
}

@MainActor func testBargeInIgnoresSpeechBeforeArmDelay() async {
    let rig = await connectedRig()
    rig.coordinator.heard("start the timer", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    rig.coordinator.heard("actually wait", isFinal: true)
    check("no barge-in during arm delay", rig.coordinator.state.phase == .speaking)
}

@MainActor func testBargeInWithStableSpeech() async {
    let rig = await connectedRig()
    rig.coordinator.heard("read the news", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    rig.clock.advance(1.0)
    rig.coordinator.heard("hold on a second", isFinal: false)
    rig.clock.advance(0.6)
    rig.coordinator.tick()
    check("stable speech barges in", rig.coordinator.state.phase == .listening)
    check("barge-in stops audio", rig.speaker.stops >= 1)
    check("interruption not submitted", rig.coordinator.state.accepted == ["read the news"])
}

@MainActor func testMuteDuringSpeechStopsReply() async {
    let rig = await connectedRig()
    rig.coordinator.heard("sing a song", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    rig.coordinator.toggleMute()
    check("mute stops the reply", rig.speaker.stops >= 1)
    check("mute during speech shows muted", rig.coordinator.state.phase == .muted)
}

@MainActor func testEndClearsBargeInWatch() async {
    let rig = await connectedRig()
    rig.coordinator.heard("hello", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    rig.coordinator.hangUp()
    rig.clock.advance(2.0)
    rig.coordinator.tick()
    check("ended call ignores late ticks", rig.coordinator.state.phase == .ended)
    check("ended call stays ended", rig.coordinator.state.endReason == .userHangUp)
}

@MainActor func testBargeInStopsSpeech() async {
    let rig = await connectedRig()
    rig.coordinator.heard("tell me a story", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    rig.coordinator.bargeIn()
    check("barge-in stops the speaker", rig.speaker.stops >= 1)
    check("barge-in returns to listening", rig.coordinator.state.phase == .listening)
    check("barge-in submits nothing", rig.coordinator.state.accepted == ["tell me a story"])
}

@MainActor func testBackendFailureKeepsTranscript() async {
    let rig = await connectedRig()
    rig.talker.error = TestFailure.refused
    rig.coordinator.onUnsentTranscript = { _ in }
    var kept: String?
    rig.coordinator.onUnsentTranscript = { kept = $0 }
    rig.coordinator.heard("book a table", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase == .thinking {
        await Task.yield()
    }
    check("backend failure ends call", rig.coordinator.state.phase == .ended)
    check("backend failure keeps transcript", kept == "book a table")
    check("backend failure cleans up", rig.listener.endCalls == 1 && rig.speaker.stops >= 0)
}

@MainActor func testHangUpCleansUp() async {
    let rig = await connectedRig()
    rig.coordinator.hangUp()
    check("hang up ends call", rig.coordinator.state.phase == .ended)
    check("hang up reason", rig.coordinator.state.endReason == .userHangUp)
    check("hang up stops capture", rig.listener.endCalls == 1)
    check("hang up restores audio", rig.audio.restoreCount == 1)
    check("hang up reports end", rig.system.ended.count == 1)
}

@MainActor func testEndIsIdempotent() async {
    let rig = await connectedRig()
    rig.coordinator.end(.userHangUp)
    rig.coordinator.end(.interrupted)
    check("end keeps first reason", rig.coordinator.state.endReason == .userHangUp)
    check("end reports once", rig.system.ended.count == 1)
    check("end restores once", rig.audio.restoreCount == 1)
}

@MainActor func testSystemMuteAndEnd() async {
    let rig = await connectedRig()
    rig.coordinator.systemMuted(true)
    check("system mute applies", rig.coordinator.state.phase == .muted)
    check("system mute not echoed back", rig.system.muteReports.isEmpty)
    let mutesAfterFirst = rig.listener.mutes.count
    rig.coordinator.systemMuted(true)
    check("system mute repeated is a no-op", rig.listener.mutes.count == mutesAfterFirst)

    rig.coordinator.systemEndedCall()
    check("system end stops call", rig.coordinator.state.phase == .ended)
    check("system end keeps its own reason", rig.coordinator.state.endReason == .systemEnded)
}

@MainActor func testInterruptionEndsCall() async {
    let rig = await connectedRig()
    rig.coordinator.audioDidDeactivate()
    check("audio deactivation ends call", rig.coordinator.state.phase == .ended)
    check("interruption reason", rig.coordinator.state.endReason == .interrupted)
}

@MainActor func testListeningInterruptionKeepsWords() async {
    let rig = await connectedRig()
    var kept: String?
    rig.coordinator.onUnsentTranscript = { kept = $0 }
    rig.coordinator.heard("send the report", isFinal: false)
    rig.listener.onInterrupted?()
    check("interruption keeps partial", kept == "send the report")
    check("interruption ends call", rig.coordinator.state.phase == .ended)
}

@MainActor func testRouteChangeDuringSpeechStopsReply() async {
    let rig = await connectedRig()
    rig.coordinator.heard("one more thing", isFinal: true)
    for _ in 0..<20 where rig.coordinator.state.phase != .speaking {
        await Task.yield()
    }
    rig.listener.onRouteChanged?()
    check("route change during speech listens", rig.coordinator.state.phase == .listening)
    check("route change does not submit", rig.coordinator.state.accepted == ["one more thing"])
}

@MainActor func testCaptureFailureEndsCall() async {
    let rig = Rig()
    _ = await rig.coordinator.start()
    rig.listener.failNextStart = true
    rig.coordinator.audioDidActivate()
    check("capture failure ends call", rig.coordinator.state.phase == .ended)
    check("capture failure is a speech reason", rig.coordinator.state.endReason?.offersRetry == true)
}

@MainActor func testResetReturnsToIdle() async {
    let rig = await connectedRig()
    rig.coordinator.hangUp()
    rig.coordinator.reset()
    check("reset clears the call", rig.coordinator.state.phase == .inactive)
    check("reset clears the id", rig.coordinator.state.callID == nil)
}

@MainActor func testDurationFormat() {
    check("duration seconds", CallStateMachine.duration(7) == "0:07")
    check("duration minutes", CallStateMachine.duration(723) == "12:03")
    check("duration hours", CallStateMachine.duration(3723) == "1:02:03")
    check("duration never negative", CallStateMachine.duration(-5) == "0:00")
}

@MainActor func testAudioPlan() {
    check("demo on a headset", CallAudioPlan.prefersSpeaker(hasExternalRoute: true) == false)
    check("speaker without a headset", CallAudioPlan.prefersSpeaker(hasExternalRoute: false) == true)
    check("microphone denial maps", CallAudioPlan.canStart(microphoneGranted: false, speechGranted: true) == .microphoneDenied)
    check("speech denial maps", CallAudioPlan.canStart(microphoneGranted: true, speechGranted: false) == .speechDenied)
    check("granted starts", CallAudioPlan.canStart(microphoneGranted: true, speechGranted: true) == nil)
    check("voice chat category", CallAudioPlan.categoryName == "playAndRecord")
    check("voice chat mode", CallAudioPlan.modeName == "voiceChat")
}
