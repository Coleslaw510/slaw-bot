#!/usr/bin/env bash
# Installs the ntfy watcher so it survives reboots and crashes.
#
#   sudo ./tools/install_watcher.sh --server http://HOST:3000
#
# On a normal host (systemd) this installs a service. On a container without an
# init system it starts a supervised loop and, if cron exists, adds @reboot.
# Running it twice is safe: it reuses the existing topic.
set -euo pipefail

SERVER="http://127.0.0.1:3000"
TOPIC=""
INTERVAL="20"
CONF_DIR="/etc/slawbot"
CONF="$CONF_DIR/ntfy-watch.conf"
APP_DIR="/opt/slawbot"
SCRIPT_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ntfy_watch.py"
UNIT_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/slawbot-ntfy.service"
LOG="/var/log/slawbot-ntfy.log"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server)   SERVER="$2"; shift 2 ;;
    --topic)    TOPIC="$2"; shift 2 ;;
    --interval) INTERVAL="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

if [[ $EUID -ne 0 ]]; then
  echo "run with sudo" >&2
  exit 1
fi

command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }
mkdir -p "$CONF_DIR" "$APP_DIR"
install -m 0755 "$SCRIPT_SRC" "$APP_DIR/ntfy_watch.py"

if [[ -f "$CONF" && -z "$TOPIC" ]]; then
  TOPIC="$(grep -E '^TOPIC=' "$CONF" | cut -d= -f2- | tr -d '"')"
  EXISTING_SERVER="$(grep -E '^SERVER=' "$CONF" | cut -d= -f2- | tr -d '"')"
  SERVER="${EXISTING_SERVER:-$SERVER}"
fi

if [[ -z "$TOPIC" ]]; then
  TOPIC="slawbot-$(python3 -c 'import secrets,string;a=string.ascii_lowercase+string.digits;print("".join(secrets.choice(a) for _ in range(12)))')"
fi

umask 077
cat > "$CONF" <<EOF
# Slaw Bot ntfy watcher. The topic is the secret: keep this file at 0600.
SERVER=$SERVER
TOPIC=$TOPIC
NTFY=https://ntfy.sh
INTERVAL=$INTERVAL
TOKEN=
NTFY_TOKEN=
EOF
chmod 0600 "$CONF"

# Fail fast on a wrong server so the user hears about it now, not later.
if ! python3 "$APP_DIR/ntfy_watch.py" --config "$CONF" --once >/dev/null 2>&1; then
  echo "warning: could not read conversations from $SERVER (continuing anyway)" >&2
fi

started=""
if [[ -d /run/systemd/system ]] && systemctl is-system-running >/dev/null 2>&1; then
  install -m 0644 "$UNIT_SRC" /etc/systemd/system/slawbot-ntfy.service
  systemctl daemon-reload
  systemctl enable --now slawbot-ntfy.service
  started="systemd service slawbot-ntfy"
else
  pkill -f "$APP_DIR/ntfy_watch.py" 2>/dev/null || true
  sleep 0.3
  # A loop keeps the watcher alive if Python exits on a transient error.
  setsid nohup bash -c "while :; do python3 $APP_DIR/ntfy_watch.py --config $CONF; sleep 5; done" \
    >> "$LOG" 2>&1 < /dev/null &
  started="background loop, log at $LOG"

  if command -v crontab >/dev/null; then
    LINE="*/5 * * * * pgrep -f '$APP_DIR/ntfy_watch.py' >/dev/null || setsid nohup bash -c 'while :; do python3 $APP_DIR/ntfy_watch.py --config $CONF; sleep 5; done' >> $LOG 2>&1"
    ( crontab -l 2>/dev/null | grep -vF "$APP_DIR/ntfy_watch.py" ; echo "$LINE" ) | crontab -
    started="$started, cron watchdog added"
  fi
fi

echo
echo "watcher installed ($started)"
echo "server: $SERVER"
echo "topic:  $TOPIC"
echo
echo "In the ntfy app, subscribe to that topic on ntfy.sh."
echo "In Slaw Bot, paste the same topic in Settings -> Notifications."
