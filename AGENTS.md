# Slaw Bot — repository notes

SwiftUI iOS client ("Slaw Bot", `com.slawbot.app`) for a self-hosted OpenHands
V1 server. XcodeGen generates the project from `project.yml`; GitHub Actions
builds an unsigned IPA that the user sideloads with Signulous.

## Release invariants — do not break these

These come from real breakage. Builds 21–24 failed with Signulous "Unable to
sign"; build 25 restored the package Signulous accepts.

1. **`CFBundleVersion` must be `1`.** Signers reject any other value. Every IPA
   that installed (builds 9–20, 25) shipped `1`. Do not raise it to show a build
   number; the build number lives in the release title, from
   `github.run_number`. CI fails the build if this drifts.
2. **`UIUserInterfaceStyle` must be absent** from `Info.plist` so the app follows
   the system theme. CI fails the build if it is present.
3. **Ship unsigned.** No `codesign`, no ad-hoc signature, no `_CodeSignature`.
   An earlier attempt to ad-hoc sign (#2) was reverted (#3) and is not the fix.
4. Keep the IPA layout plain: `Payload/SlawBot.app/…`, executable mode `0755`.

An "Unable to sign" report after these hold is an Apple-ID app-id problem, not a
package problem: delete the old copy on the device, or sign under a new bundle
id such as `com.slawbot.app2`.

## Verifying a release

Never trust the workflow's green check alone. Inspect the published asset:

```bash
curl -sL -o /tmp/x.ipa \
  https://github.com/Coleslaw510/slaw-bot/releases/download/latest/SlawBot-unsigned.ipa
python3 - <<'PY'
import zipfile, plistlib
z = zipfile.ZipFile("/tmp/x.ipa")
p = plistlib.loads(z.read("Payload/SlawBot.app/Info.plist"))
print(p["CFBundleIdentifier"], p["CFBundleVersion"], p.get("UIUserInterfaceStyle", "<absent>"))
print(any("_CodeSignature/" in n for n in z.namelist()), z.testzip())
PY
```

Expected: `com.slawbot.app 1 <absent> False None`. Compare against a known-good
artifact when something breaks — `gh api
repos/Coleslaw510/slaw-bot/actions/runs/<id>/artifacts` then download the zip
with `gh api …/artifacts/<id>/zip`. Diffing the plist, the Mach-O load commands
and the zip entry modes is how the real cause was found both times; do that
before theorising.

## Build and CI

- Do not run `xcodebuild` in this Linux workspace. `.github/workflows/build-ipa.yml`
  builds on `macos-latest` and publishes a `latest` release (tag is deleted and
  recreated each push to `main`).
- Build numbers in the release title (`build N`) are workflow run numbers; they
  are unrelated to `CFBundleVersion`.
- Config: iOS 17 minimum, `UIDeviceFamily` 1,2, `SWIFT_STRICT_CONCURRENCY:
  minimal`, `GENERATE_INFOPLIST_FILE: NO` with `Sources/Info.plist`.

## Architecture

- `AppStore` is the root `ObservableObject`; it owns `PreviewStore`,
  `UnreadStore`, `NotifyStore` and the polling loop. Extensions live in
  `AppStore+*.swift` (keep them there rather than growing `AppStore.swift`).
- `UnreadStore` compares each refresh with a persisted snapshot of execution
 status, `updated_at`, and preview text, including the first refresh after a
 cold launch. The server does not move `updated_at` when a task finishes.
 `AppStore.openChatId` suppresses dots for the conversation on screen.
- `PreviewStore` caches the newest message line per conversation. The app server
 returns no events on this deployment, so previews come from opened chats plus
 one runtime backfill at a time, executing conversations first. `ActivityStore`
 keeps the current plan and action for the home row.
- Live events stream from the sandbox runtime, not the app server;
  `RuntimeURL.resolve` handles the host override.
- `ChatStore` builds the timeline; `ChatTimelineView` uses
  `.defaultScrollAnchor(.bottom)` and only re-pins when the user is at the bottom.

## Voice (Stage 3)

- Push-to-talk lives in `Sources/Voice/`. `VoiceSession` is the only state
  machine (`VoiceState`): permission → listen → transcribe → send → speak.
  `SpeechCapture` owns `AVAudioEngine` + `SFSpeechAudioBufferRecognitionRequest`;
  `AppleSpeechSpeaker` owns `AVSpeechSynthesizer` behind `VoiceSpeaking`.
  The flow steps are in `VoiceSession+Flow.swift` so neither file is long.
- The gesture is press-and-hold: `VoiceMicButton` tracks the finger with a
  zero-distance `DragGesture` and calls `pressBegan`, `pressEnded(held:)` and
  `pressCancelled`. Release sends; a slide-off cancels; a press shorter than
  0.35 s only shows a hint. A press while `speaking` stops the speaker.
  VoiceOver and Switch Control use the `accessibilityAction` toggle instead.
- A release that lands while the permission prompt is still open bumps the
  `generation`, so the late start is dropped and nothing listens forever. The
  same guard drops a `stop()` that finishes after `cancel()`.
- Voice chat posts to the talker, never to OpenHands.
  `TalkerEndpoint.url(from:)` rewrites the configured server port to 8010, and
  `AppStore.voiceClient` builds the client. The talker gets no access token.
- Talker answers are local turns (`ChatStore.voiceMessages`) merged into the
  timeline by `ChatTimelineBuilder(local:)`. The sandbox never sees them, so they
  are not persisted and are capped at 40 messages per visit.
- `/chat` returns one complete reply, so the whole answer is spoken. Sentence
  streaming needs a backend change and is a documented follow-up.
- Audio is never uploaded to the VM; on-device recognition is requested when
  the device supports it.
- Typed chat never depends on voice. A denied microphone or speech permission
  becomes `VoiceState.unavailable`, which shows an "Open Settings" button and
  leaves the text field usable. A failed talker send moves the transcript into
  the draft (`VoiceSession.takeUnsentTranscript`) instead of losing it.

## Voice selection

- `VoicePreference` stores only the identifier under `slawbot.voiceIdentifier`.
  The voice is looked up again on every launch, so a removed voice falls back to
  the default `en-US` voice instead of leaving the app silent.
- `AppleVoiceCatalog` is the only file that touches `AVSpeechSynthesisVoice`.
  `VoiceCatalog` holds the rules (sorting, dedupe, Siri match, Personal Voice
  exclusion) so they are testable on Linux.
- Siri voices are matched by identifier or name, never by one fixed spelling;
  `siriVoice3` falls back to the third English Siri voice when iOS does not
  number them. A device with no Siri voice simply shows no Siri row.
  `VoiceCatalog.pickerGroups` puts an installed Siri Voice 3 in its own leading
  section and removes it from the language list, so no voice appears twice.
- `VoiceCatalog.choice` has three cases: `selected`, `fallbackDefault` and
  `unset`. An unset preference keeps the old locale-based default; a saved but
  missing voice falls back to the standard `en-US` voice.
- `AppleSpeechSpeaker.preference` is resolved per utterance, so a Settings
  change applies to the next reply without recreating the synthesizer.

## Call mode (CallKit)

- `Sources/Call/` holds the call: `CallStateMachine` (pure state),
  `CallCoordinator` (listen → send → speak loop), `CallCoordinator+Turn`,
  `UtteranceGate` (end of speech), `BargeInDetector` (interrupting Slaw),
  `CallAudioPlan`/`CallAudioSession` (session rules), `CallKitController`
  (`CXProvider`/`CXCallController`) and `CallSession` (SwiftUI handle).
- This is an in-app VoIP-style call, not a cellular call. It dials nothing; the
  handle is the generic label "Slaw Bot". Answers still come from the talker
  `/chat` endpoint, so there is no second chat protocol.
- CallKit owns `AVAudioSession` activation. `CallAudioSession.activateForCall`
  sets `.playAndRecord`/`.voiceChat` only; capture starts from `didActivate`,
  and `restoreAfterCall` puts the previous category back. `activateForCall` is
  skipped unless the call is still `.connecting`, so a second activation after
  a route change cannot restart a reply. `restoreAfterCall` does nothing when no
  call category was ever applied.
- End of utterance needs one of three signals: the recognizer's final result, a
  partial stable for 0.45 s, or 0.9 s of silence. `UtteranceGate` picks one, so
  the same words are never sent twice; the state machine also drops a repeat
  inside five seconds.
- While Slaw speaks, capture stays open only to hear a barge-in. The echo of
  the reply is dropped by `UtteranceGate.isEcho` and `BargeInDetector`, so the
  app never answers itself.
- Mute removes the audio tap but keeps the call and recognizer alive; unmute
  installs a fresh tap. Unmuting during `.thinking` does not open the mic.
- `CallKitController.abandon` reports an end only for a call CallKit knows
  about. A permission denial ends before the call exists.
- The chat screen ends the call on background, on `onDisappear`, and when the
  chat closes, so no stale system call is left.
- A CallKit end with no reason from the app is reported as `.systemEnded`, not
  as a user hang-up. CallKit start timeouts only fail a call that has not
  activated yet, so a slow hang-up cannot show a bogus failure.

## Notifications (ntfy)

`tools/ntfy_watch.py` polls `app-conversations/search` and pushes completion and
error messages to the user's ntfy topic. Tests: `python3 -m unittest
tools.test_ntfy_watch`. Deploy with `sudo tools/install_watcher.sh`; the config
is root-only at `/etc/slawbot/ntfy-watch.conf` and the log is
`/var/log/slawbot-ntfy.log`. The deployed copy must match the repo copy — diff
them after any edit.

## LLM profiles

- Profiles live on the app server, not the sandbox:
  `GET/POST/DELETE /api/v1/settings/profiles[/{name}]`,
  `POST /api/v1/settings/profiles/{name}/activate`, and
  `POST /api/v1/app-conversations/{id}/switch_profile` with
  `{"profile_name": "..."}`.
- `switch_profile` only accepts a sandbox that is already `RUNNING`; it
  answers `409` until then, so `AppStore.applyProfile` retries briefly.
- Saving a profile without `api_key` keeps the stored key. An empty
  `base_url` is sent as `null` and means the provider default.
- `ConversationModelChoice` remembers the profile per conversation in
  `UserDefaults`, so the chat header chip survives relaunches.
- `NewConversationView` picks a profile before start and applies it after the
  sandbox is up; `ConversationModelSheet` switches it later.

## UI

- Monochrome ink palette with glass surfaces (`Theme.accent` is ink, not
  blue). Use `AvatarImage`/`GlassAvatar` (monogram), never cartoon art.
- Buttons, cards and fields come from `CommonViews` (`SectionCard`,
  `SettingsField`, `IconButton`, `EmptyStateView`). Reuse them instead of
  adding bespoke styles.
- Two balance chips sit in the home header: DeepSeek (real balance) and
  DeepInfra (spend plus a manual starting balance, because DeepInfra has no
  balance endpoint).

## Chat ordering

- The app server mirrors the user's `MessageEvent`, but the assistant reply
  only arrives over the runtime socket. A sent message is stamped in server
  time (`ChatStore.serverNow`) so it keeps its place above the reply even when
  the phone clock drifts, and `ChatTimelineBuilder` drops a duplicate user line
  that repeats within five seconds. Sorting uses the server timestamp first,
  with arrival sequence only as a tiebreaker. If a message still lands below the
  reply, the two echoes have different text — check `sameTurn` in
  `ChatStore+Ingest`.

## Call mode (CallKit)

- `Info.plist` must keep `voip` in `UIBackgroundModes`. Without it CallKit
  refuses `CXStartCallAction` with requesttransaction error 1
  (`CXErrorCodeRequestTransactionError.unentitled`), which is the "Audio could
  not start … error 1" report from a device. The app is in-app VoIP over the
  talker; no PushKit and no cellular calling.
- `CallKitController` owns one `CXProvider` and one `CXCallController` for the
  whole session. Keep both strongly retained until the call ends.
- The provider is configured and its delegate set before any transaction.
- One start per call: `requestedStartID` blocks a second transaction, and
  `forgetFinishedCall()` clears it so Try Again gets a fresh UUID.
- Never name a protocol requirement `release()`. `NSObject` already declares
  `release` as unavailable on Darwin, and the inherited selector cannot witness
  the requirement, so the type silently stops conforming. That broke the macOS
  build once; the method is `forgetFinishedCall()` for this reason.
- CallKit owns activation. Set the category only in
  `provider(_:didActivate:)`; never call `setActive` first.
- Apple's recognition task is one-shot. In call mode it ends after an utterance
  (silence endpoint or "no speech detected"), so `SpeechCapture` must start a
  fresh task and point the tap at the new request. A dead task left the call on
  "Listening" forever in build 47. `RecognitionRestart` bounds only a hot failure
  loop; ordinary silence restarts forever. `taskToken` drops a cancelled task's
  late callback so a restart cannot loop on its own cancellation.
- `reportOutgoingCall(with:connectedAt:)` runs only after capture starts.
- Every end path releases audio, cancels capture, reports the end, clears the
  call id and returns the screen to idle. `CallKitErrorReport.describe` logs the
  full `NSError`; `CallKitTransactionDiagnostic` maps the code for the screen.

## Conventions

- Keep every `.swift` file under 250 lines.
- Verify Swift by review; CI is the compiler.
- Commit to `main` directly; the push triggers the release build.
