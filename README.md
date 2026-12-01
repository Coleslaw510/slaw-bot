[![Build unsigned IPA](https://github.com/Coleslaw510/slaw-bot/actions/workflows/build-ipa.yml/badge.svg)](https://github.com/Coleslaw510/slaw-bot/actions/workflows/build-ipa.yml)

# Slaw Bot — iOS client for OpenHands

A native SwiftUI client for the OpenHands V1 API. The home list works like a
messages app: each conversation shows its latest line, an unread dot, and a
relative time. Opening a thread lands on the newest message, and the composer
is named after the thread ("Message Jarvis"). It creates new sandboxes and
pauses or resumes them. Closing a conversation deletes it and
releases its sandbox when nothing else uses it. Settings cover the server
connection, model profiles, the LLM key, and agent secrets.

## Requirements

- Xcode 16 or newer (iOS 17 deployment target)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- An OpenHands server reachable from the iPhone/iPad. Set its address in
  Settings on first launch.

## Build and sign

```bash
xcodegen generate
open SlawBot.xcodeproj
```

In Xcode:

1. Select the `SlawBot` target → Signing & Capabilities.
2. Choose your Team and set a unique bundle identifier
   (`com.slawbot.app` is only a default).
3. Select your device and Run.

The app uses automatic signing and has no paid-account-only entitlements. A free
Apple ID works for a seven-day build. The project is generated from
`project.yml`; the `.xcodeproj` is intentionally not committed.

## Prebuilt unsigned IPA

Every push to `main` builds an unsigned IPA on a macOS GitHub runner:

```
https://github.com/Coleslaw510/slaw-bot/releases/latest/download/SlawBot-unsigned.ipa
```

GitHub also keeps it as a workflow artifact. The IPA is unsigned, so sign it
with Signulous, Sideloadly, AltStore/SideStore, or your own development
certificate before installing.

Two package details are load-bearing for Signulous and are checked in CI:

- `CFBundleVersion` must be `1`. Signers report "Unable to sign" for any other
  value, so the build number lives in the release title instead.
- `UIUserInterfaceStyle` must be absent so the app follows the system theme.

## Connect

Open the gear button and set:

- **Server URL** — include the host and port, for example
  `http://192.168.1.20:3000` or `https://slawbot.example.com`.
- **Access token** — only if your server requires one. It is stored in the
  iOS Keychain.
- **Runtime host** — optional. Only needed when the sandbox runtime port is
  not reachable from the phone. `{port}` is replaced with that conversation's
  runtime port, so `runtime.example.com:{port}` reaches a per-sandbox proxy.
  A bare host clears the port; a full URL keeps the port you type.

iOS asks for Local Network permission the first time the app contacts a private
address. Allow it, or put both devices on the same VPN/Tailscale network.

## What works

- Conversation list with Active/Recent sections, search, All/Working/New filters,
  pull to refresh, and older pages beyond the first hundred. Archived and
  missing conversations stay behind a count toggle.
- New conversation with optional title and prompt; polls the start task until
  the sandbox is ready.
- Chat history loading (newest events first), sending through the app server,
  and a runtime fallback send if that route fails.
- Photos and files from the phone. Photos are sent as image content the model
  can see, and every attachment is also copied into the sandbox at
  `/workspace/uploads/` when the runtime port is reachable. A photo still sends
  if that copy fails. Other files need the runtime.
- Live events from
  `ws(s)://<runtime>/sockets/events/<id>?resend_all=true&session_api_key=...`,
  with the same session key in the `X-Session-API-Key` header. While a step is
  actually in progress the thread shows one plain-English line, and that line
  goes away when the step finishes or nothing new arrives for 20 seconds.
  Tool output, URLs, and error dumps stay off the thread. If live events stay
  unavailable, the app polls and backs off when the runtime port is unreachable.
- Pause/resume sandbox, rename, copy conversation ID, and close (delete) a
  conversation with confirmation. Closing deletes the conversation and
  releases its sandbox when no other conversation shares it. Archived records
  can be deleted too, so old conversations can be cleaned up from the phone.
- Model picker, LLM key/base URL, profiles activation, and custom secrets
  (write-only on the server).
- Per-conversation cartoon avatars generated deterministically from the ID; no
  avatar image assets are required.
- Appearance setting with System, Light and Dark. The whole interface, launch
  screen and navigation bars follow the choice.
- Unsent chat drafts are saved per conversation in `UserDefaults`, so leaving
  a chat with the Back button and returning restores what you were typing.
- DeepSeek balance in a menu at the top left of the home screen. Add a DeepSeek
  API key once and the app reads the balance from the official
  `GET /user/balance` endpoint; "Open usage" jumps to the web page for history.
- DeepInfra balance next to it. DeepInfra has no balance endpoint, so the app
  reads this month's spend from `GET /payment/usage` and subtracts it from a
  starting balance you type in and update when you top up.
- Push-to-talk voice chat. Hold the mic, speak, and let go. Your words go to
  Slaw through the talker on port 8010, the reply appears in the thread, and the
  app reads it back. Typed chat and voice share the same composer.

## Voice (push-to-talk)

The mic button in the composer records only while you hold it. Release to send;
slide off the button to cancel. A press shorter than a third of a second shows a
hint and sends nothing. While a reply is playing, the same button stops it.

- **Permissions.** The first hold asks for the microphone and for speech
  recognition. If either is denied, the app shows a short line and an **Open
  Settings** button. Text chat keeps working, so you are never blocked.
- **Backend.** Voice posts to the talker, a separate small service on the same
  host as the OpenHands server, on port 8010. It needs no access token. If the
  talker cannot be reached, your words move into the text box so you can retry.
- **Privacy.** Audio is never uploaded to the OpenHands sandbox. The app asks
  Apple to recognize speech on the device when the device supports it.
- **Turns.** Voice answers are local to the chat screen. The sandbox never sees
  them, so they are not saved to the server and are cleared when you leave.

The talker replies with one complete answer, so the whole answer is spoken.
Streaming it sentence by sentence needs a backend change.

## Appearance and drafts

Set **Appearance** in Settings to System, Light or Dark. Colors are resolved
with dynamic `UIColor` values, so switching is instant and does not need a
restart. `NSUserDefaults` stores the choice under `slawbot.appearance`.

Chat drafts use `DraftStore` (`slawbot.draft.<conversation id>`). The composer
saves on every change and on disappear, and clears the entry when a message is
sent. If sending fails, the text is put back in the composer and stays saved.

## DeepSeek balance

The balance menu talks directly to `https://api.deepseek.com/user/balance` with
`Authorization: Bearer <key>`. The key is the same one that runs DeepSeek
models, created at platform.deepseek.com under API keys; it is stored only in
the iOS Keychain (`slawbot.deepseekKey`) and never sent to the OpenHands
server. The web usage page still needs a browser login, so the app links to it
instead of scraping it.

## DeepInfra balance

DeepInfra does not publish a balance endpoint. The balance menu reads spend from
`GET https://api.deepinfra.com/payment/usage?from=current-2` with
`Authorization: Bearer <key>`, which needs a key with the `billing:read` scope.
It then subtracts this month's total from a starting balance stored in
`UserDefaults` (`slawbot.deepinfraStartingBalance`), which the user edits
whenever they top up. `GET /payment/checklist` is read as a bonus: when the key
can see it and `stripe_balance` is non-zero, that real figure wins. The API key
lives only in the Keychain (`slawbot.deepinfraKey`) and is sent only to
`api.deepinfra.com`.

## Notifications (ntfy)

A sideloaded app cannot receive APNs pushes itself, but the official
[ntfy](https://ntfy.sh) app can. Slaw Bot publishes an HTTP message to an ntfy
topic, and ntfy delivers it to the phone.

1. Install **ntfy** from the App Store.
2. In Slaw Bot: Settings → Notifications → **Generate** a topic, then
   **Send test notification**.
3. In ntfy: tap **+**, pick the same server (`ntfy.sh` by default), and
   subscribe to that exact topic name.
4. Turn on **Enabled** and pick whether finishes, failures, or both should
   notify.

A topic name is the only secret: anyone who knows it can read and publish to
it, so keep the generated random one. For a private topic, add an access token
in Slaw Bot and create the same user on the ntfy server.

`{title, message, priority, tags}` is posted as JSON to the ntfy server root,
because JSON sent to `/{topic}` would be shown as raw text.

### Notifications while the phone is locked

iOS suspends the app in the background, so Slaw Bot can only notice a finished
task while it is running. For locked-screen delivery, run the watcher on an
always-on machine — the OpenHands host is the obvious choice:

```bash
sudo ./tools/install_watcher.sh --server http://100.123.198.55:3000
```

The installer prints the topic, then keeps the watcher running: a `systemd`
service where systemd is available, otherwise a supervised background loop with
a `cron` restart entry. Rerun it to change the server; it keeps the existing
topic. Settings live in `/etc/slawbot/ntfy-watch.conf` (mode 0600) so the topic
never shows up in `ps`.

Paste the printed topic into Slaw Bot → Settings → Notifications, and subscribe
to it in ntfy. To run it by hand:

```bash
python3 tools/ntfy_watch.py --config /etc/slawbot/ntfy-watch.conf
python3 tools/ntfy_watch.py --config /etc/slawbot/ntfy-watch.conf --once
```

It polls `app-conversations/search` every 5 s, tracks `execution_status`
transitions, and publishes the same kind of message. A task that starts and
finishes between two polls is still reported once. Tests live in
`tools/test_ntfy_watch.py` (`python3 -m unittest tools.test_ntfy_watch`). `--token` covers a server that needs an
access token and `--ntfy-token` covers a protected topic.

## Security notes

- The access token is kept in the Keychain, not in `UserDefaults`.
- The DeepSeek API key for the balance menu is also kept in the Keychain and is
  only sent to `api.deepseek.com`, never to the OpenHands server.
- The ntfy access token is kept in the Keychain (`slawbot.notifyToken`). The
  topic name is not secret from the server, but it acts as the only secret on
  public ntfy.sh, so treat it like a password.
- Secret values are only sent to the server; the API never returns them.
- `/etc/slawbot/ntfy-watch.conf` holds the watcher topic and is readable only by
  root. The background loop runs as root, so the file is not world-readable.
- Prefer HTTPS or a private VPN/Tailscale link. The default HTTP server URL
  sends the bearer token in clear text on the local network.
- The app ships with ATS allowing HTTP so a LAN OpenHands server works. Remove
  `NSAllowsArbitraryLoads` if you only use HTTPS.

## API surface

The client uses these V1 endpoints:

- `GET /api/v1/app-conversations/search`
- `GET/PATCH/DELETE /api/v1/app-conversations[/{id}]`
- `POST /api/v1/app-conversations`
- `GET /api/v1/app-conversations/start-tasks`
- `POST /api/v1/app-conversations/{id}/send-message`
- `POST /api/v1/sandboxes/{id}/pause|resume`
- `GET /api/v1/settings`, `POST /api/v1/settings`
- `GET /api/v1/settings/profiles`, `POST /api/v1/settings/profiles/{name}/activate`
- `GET /api/v1/config/models/search`
- `GET /api/v1/secrets/search`, `POST /api/v1/secrets`, `DELETE /api/v1/secrets/{name}`
- `GET /api/v1/conversation/{id}/events/search`
- Runtime: `POST /api/conversations/{id}/events`, `WS /sockets/events/{id}`
- Runtime files: `POST /api/file/upload?path=`

## What the phone cannot force the agent to say

The status card can only show a plan, a thought, or a current action when the
server emits them. OpenHands puts those on `ActionEvent` (`thought`, `summary`)
and on `TaskTrackerAction` (`task_list`). While the model is still deciding,
the card says "Planning the next step" and counts seconds since the last event.

To make the agent announce the plan before it acts, add this to the agent
prompt or a skill on the OpenHands host:

```text
Before any other tool, update the task tracker with the plan. Put the immediate
next action in the thought field of every tool call, in one sentence.
```

That is a server-side prompt change. The iOS app already renders it.

Image understanding also requires a vision-capable model. The app sends
`ImageContent` data URLs either way. Non-image files are not inlined into the
model context; the agent reads them from the sandbox path in the message.

## Live chat needs the runtime port

The app server on port 3000 does not carry the agent event stream. Both this
app and the official web client connect to the sandbox runtime on its own port
(for example `54371`). If that port is bound to the server's localhost only,
the phone cannot receive replies or live tool output even though the
conversation list and settings load. Expose the runtime port on the same host
as the app server, or point **Runtime host** at a forwarder that can reach it.
The official web client uses the same direct connection, so this is a server
networking requirement, not an app-specific one.

## Verified against a live server

These were checked against a self-hosted OpenHands V1 server:

- `GET /api/v1/settings` returns `agent_settings.llm.model` and `base_url`
  (the response has no top-level `llm_api_key_set`; the app derives "key is
  set" from `GET /api/v1/settings/profiles` instead).
- `GET /api/v1/settings/profiles` returns `profiles[]` and `active_profile`.
- `GET /api/v1/config/models/search?limit=&query=&verified__eq=true` returns
  `items[]` with `provider` and `name`.
- `GET /api/v1/secrets/search` returns `items[]`; secret values are never
  returned.
- `GET /api/v1/app-conversations/start-tasks?ids=<id>` accepts the 32-char hex
  conversation id and returns `[null]` once a task is consumed.
- `DELETE /api/v1/app-conversations/{id}` removes the record and releases the
  sandbox when nothing else uses it; this is the same behaviour the web client
  relies on.

Not verifiable without a Mac: the Xcode build and on-device signing. The Swift
sources pass a syntax parse; run `xcodegen generate` and build in Xcode 16.
