# Slaw Bot talker

A small service that sits between the Slaw Bot app and OpenHands. It chats
briefly, decides when real work is needed, starts an OpenHands task in the
background, and answers "how's that going?". Stage 1 covers chat and tasks;
memory is included in Stage 2; talk mode and check-ins come in later stages.

## What Stage 1 does

- `POST /chat` — one message in, a 1–3 sentence reply out. If the message asks
  for real work, the talker writes a task prompt, starts an OpenHands
  conversation, and replies "on it" without waiting.
- `GET /tasks` — running and recent tasks with a plain-English status.
- `GET /health` — version, model, and whether the DeepInfra key is set.
- `GET /memory` / `PUT /memory` — read or replace the human-editable Markdown memory.
- `GET /` — a small browser chat page for a quick test on the phone.

When the user explicitly says “remember that …” or gives a correction, the talker appends a fact to `memory.md`; every chat and task prompt receives the current memory. The iOS Settings screen can edit and save the Markdown directly.

The conversational model is DeepInfra's OpenAI-compatible endpoint. The talker
asks it for one small JSON object so a single call both answers and decides.

## Install on the VM

The service is meant to run on the same host as OpenHands, over Tailscale.

```bash
# from a checkout of this repo on the VM
sudo ./talker/install.sh --host 0.0.0.0 --port 8010
```

The installer:

- creates a `slawbot` system user,
- copies the code to `/opt/slawbot/talker` and builds a virtualenv,
- writes a 0600 env file at `/etc/slawbot/talker.env` (asks for the DeepInfra
  key on first run; upgrades keep the existing file),
- keeps state in `/var/lib/slawbot/talker`,
- installs and starts `slawbot-talker.service` (systemd), or a supervised loop
  where systemd is absent.

Check it:

```bash
curl -s http://127.0.0.1:8010/health
curl -s -X POST http://127.0.0.1:8010/chat \
  -H 'Content-Type: application/json' -d '{"message":"hello"}'
```

To keep the service off the public interface, set `TALKER_HOST` in
`/etc/slawbot/talker.env` to the Tailscale IP and restart:
`sudo systemctl restart slawbot-talker`.

## Configuration

All settings are environment variables, read from `/etc/slawbot/talker.env`
(see `talker.env.example`). Secrets never go in the repo or the app.

| Variable | Default | Notes |
| --- | --- | --- |
| `DEEPINFRA_API_KEY` | — | Required. |
| `DEEPINFRA_BASE_URL` | `https://api.deepinfra.com/v1/openai` | OpenAI-compatible. |
| `TALKER_CHAT_MODEL` | `meta-llama/Meta-Llama-3.1-8B-Instruct` | Cheap, fast. |
| `OPENHANDS_URL` | `http://127.0.0.1:3000` | App server on this host. |
| `OPENHANDS_TOKEN` | — | Only if the server needs one. |
| `TALKER_STATE_DIR` | `/var/lib/slawbot/talker` | SQLite DB and memory live here. |
| `TALKER_HOST` / `TALKER_PORT` | `0.0.0.0` / `8010` | Bind address. |
| `NTFY_*` | — | Used from Stage 4. |

## Develop and test

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install -r talker/requirements.txt pytest pytest-asyncio
python -m pytest -q
```

Tests use a fake HTTP transport, so the talker's own logic runs for real
without a key or a live server.

## Layout

```
talker/
  config.py       env / file / defaults
  llm.py          DeepInfra chat completions
  openhands.py    create conversation, read status
  brain.py        reply-vs-task decision and task start
  store.py        SQLite: tasks, schedules, chat log
  ntfy.py         ntfy publisher (used in Stage 4)
  app.py          FastAPI routes and the test page
  install.sh      installer (systemd or supervised loop)
  slawbot-talker.service
  talker.env.example
```
