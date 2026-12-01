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

## Chat history

- Reopening a chat must show its messages, not the "Say hello" empty state.
  `ChatHistoryStore` keeps the newest 400 messages per conversation on disk and
  `ChatStore.init` loads them, so the first paint is the last transcript.
- `ChatStore+History.swift` reads live history. The app server is tried first. A
  page counts as whole only when it has both a user message and a reply, because
  the server mirrors the user's line but not the reply. Otherwise the runtime is
  read at both ends: `oldest: true` for the user's own messages, and a full read
  for the newest replies. The timeline sorts the two pages together.
- The cache fills a short page. A cached line is skipped only when the live page
  already carries the same role and text within a few seconds, so nothing shows
  twice. Do not drop cached lines for being "too new": a head plus tail read can
  leave a gap in the middle, and dropping there blanks part of a chat.
- `historyUnavailable` is set only when both sources return nothing on a
  conversation older than five minutes. The empty state then offers "Try again"
  instead of pretending the chat is new.
- History is written back on every ingest and on every send, so the cache
  matches what is on screen. `AppStore.close` forgets it with the conversation.

## Reply acknowledgement

- `ReplyIndicator` adds a local assistant placeholder after a send, so the
  thread never looks idle. It shows three dots while the message uploads, then
  one short line ("On it - working on this now.").
- The placeholder is dropped when a real assistant message or an error arrives.
  It is never saved to history. It only appears on a recent turn, so an old
  chat with a stale "running" status does not gain a line at its end.
- A failed send restores the previous execution status, so the indicator cannot
  linger after the error.

## Appearance

- `AppStore.bubbleColor` stores a `ChatBubbleColor` under
  `slawbot.bubbleColor`. `ChatBubbleColor` holds the fill and text colors; ink
  is the default and follows the monochrome palette.
- `BubbleColorCard` in Settings sets it, with a live preview underneath. The
  send button uses the same fill, so the button and the bubbles match.

## Conventions

- Keep every `.swift` file under 250 lines.
- Verify Swift by review; CI is the compiler.
- Commit to `main` directly; the push triggers the release build.
