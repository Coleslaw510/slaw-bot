#!/usr/bin/env bash
# Install the Slaw Bot talker on the OpenHands host.
#
#   sudo ./talker/install.sh                 # interactive, asks for the key
#   sudo ./talker/install.sh --port 8010 --host 0.0.0.0
#
# Creates a system user, a virtualenv under /opt/slawbot/talker, a 0600 env
# file at /etc/slawbot/talker.env, and a systemd service (or a supervised loop
# on hosts without systemd). Running it again upgrades in place and keeps the
# existing env file and database.
set -euo pipefail

HOST="0.0.0.0"
PORT="8010"
SERVICE_USER="slawbot"
APP_DIR="/opt/slawbot/talker"
CONF_DIR="/etc/slawbot"
CONF="$CONF_DIR/talker.env"
STATE_DIR="/var/lib/slawbot/talker"
UNIT_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/slawbot-talker.service"
ENV_EXAMPLE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/talker.env.example"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG="/var/log/slawbot-talker.log"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) HOST="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

if [[ $EUID -ne 0 ]]; then
  echo "run with sudo" >&2
  exit 1
fi

command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }

# System user for the service (no login shell).
if ! id "$SERVICE_USER" >/dev/null 2>&1; then
  useradd --system --home "$STATE_DIR" --shell /usr/sbin/nologin "$SERVICE_USER"
fi

mkdir -p "$APP_DIR" "$CONF_DIR" "$STATE_DIR"
chown -R "$SERVICE_USER:$SERVICE_USER" "$STATE_DIR"

# Copy the package, keeping the repo copy as the source of truth.
rm -rf "$APP_DIR/talker"
install -d "$APP_DIR/talker"
cp -R "$SRC_DIR"/*.py "$APP_DIR/talker/"
cp "$SRC_DIR/requirements.txt" "$APP_DIR/"
cp "$SRC_DIR/slawbot-talker.service" "$APP_DIR/" 2>/dev/null || true

# Virtualenv.
if [[ ! -x "$APP_DIR/venv/bin/python" ]]; then
  python3 -m venv "$APP_DIR/venv"
fi
"$APP_DIR/venv/bin/pip" install --quiet --upgrade pip
"$APP_DIR/venv/bin/pip" install --quiet -r "$APP_DIR/requirements.txt"

# Env file: create once, never overwrite secrets on upgrade.
if [[ ! -f "$CONF" ]]; then
  umask 077
  cp "$ENV_EXAMPLE" "$CONF"
  # Apply the bind settings the user asked for.
  sed -i "s|^TALKER_HOST=.*|TALKER_HOST=$HOST|" "$CONF"
  sed -i "s|^TALKER_PORT=.*|TALKER_PORT=$PORT|" "$CONF"
  sed -i "s|^TALKER_STATE_DIR=.*|TALKER_STATE_DIR=$STATE_DIR|" "$CONF"
  chown "$SERVICE_USER:$SERVICE_USER" "$CONF"
  chmod 0600 "$CONF"
  if [[ -t 0 ]]; then
    printf "DeepInfra API key (input hidden, blank to edit later): "
    read -rs DEEPINFRA_KEY || true
    echo
    if [[ -n "${DEEPINFRA_KEY:-}" ]]; then
      sed -i "s|^DEEPINFRA_API_KEY=.*|DEEPINFRA_API_KEY=$DEEPINFRA_KEY|" "$CONF"
    fi
  fi
else
  echo "keeping existing $CONF"
fi

# Sanity check that the key is present.
if ! grep -qE '^DEEPINFRA_API_KEY=.+' "$CONF"; then
  echo "warning: DEEPINFRA_API_KEY is empty in $CONF; add it before using /chat" >&2
fi

started=""
if [[ -d /run/systemd/system ]] && systemctl is-system-running >/dev/null 2>&1; then
  install -m 0644 "$UNIT_SRC" /etc/systemd/system/slawbot-talker.service
  systemctl daemon-reload
  systemctl enable slawbot-talker.service >/dev/null
  systemctl restart slawbot-talker.service
  started="systemd service slawbot-talker"
else
  pkill -f "$APP_DIR/venv/bin/uvicorn" 2>/dev/null || true
  sleep 0.3
  setsid nohup bash -c "while :; do cd $APP_DIR && $APP_DIR/venv/bin/uvicorn talker.app:app --host $HOST --port $PORT; sleep 5; done" \
    >> "$LOG" 2>&1 < /dev/null &
  started="background loop, log at $LOG"
fi

echo
echo "talker installed ($started)"
echo "listening on $HOST:$PORT"
echo "config:  $CONF (0600)"
echo "state:   $STATE_DIR"
echo
sleep 1
if curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
  echo "health check: OK"
  curl -sS "http://127.0.0.1:$PORT/health"
  echo
else
  echo "health check: not ready yet; check the log or 'journalctl -u slawbot-talker'" >&2
fi
echo
echo "Open http://<tailscale-ip>:$PORT/ on the phone to try it in a browser."
