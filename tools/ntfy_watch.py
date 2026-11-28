#!/usr/bin/env python3
"""Send an ntfy push when an OpenHands task finishes or fails.

The iOS app can only notice a finished task while it is running, because iOS
suspends background apps. Run this on any always-on machine (the OpenHands
host itself is ideal) to get notifications with the phone locked.

    ./ntfy_watch.py --server http://100.123.198.55:3000 \
                    --ntfy https://ntfy.sh --topic slawbot-abc123xyz

Only the Python standard library is used. Add --token if the OpenHands server
needs an access token, and --ntfy-token if the ntfy topic is protected.
"""

import argparse
import json
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

RUNNING = {"running", "waiting_for_confirmation"}


def request(url, payload=None, token=None, timeout=20):
    data = None
    headers = {"Accept": "application/json"}
    if payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers,
                                 method="POST" if payload is not None else "GET")
    with urllib.request.urlopen(req, timeout=timeout) as response:
        body = response.read()
        return json.loads(body) if body else {}


def fetch_conversations(server, token):
    url = f"{server}/api/v1/app-conversations/search?limit=60"
    page = request(url, token=token)
    if isinstance(page, list):
        return page
    return page.get("items", [])


def publish(ntfy, topic, message, title, priority, tags, token):
    # JSON publishing posts to the server root with the topic in the body.
    url = f"{ntfy.rstrip('/')}/"
    payload = {"topic": topic, "title": title, "message": message,
               "priority": priority, "tags": tags}
    request(url, payload, token)


def human(seconds):
    seconds = max(0, int(seconds))
    if seconds < 60:
        return f"{seconds}s"
    minutes, rest = divmod(seconds, 60)
    if minutes < 60:
        return f"{minutes}m {rest}s"
    return f"{minutes // 60}h {minutes % 60}m"


def parse_time(value):
    if not value:
        return None
    try:
        return datetime.fromisoformat(str(value).replace("Z", "+00:00")).timestamp()
    except ValueError:
        return None


class Tracker:
    """Turns a stream of conversation snapshots into finished/failed events."""

    def __init__(self, since=None):
        self.running = {}
        self.errored = {}
        self.started = {}
        self.since = since if since is not None else time.time()

    def _born_during_watch(self, item):
        """True when a conversation this watcher never saw running started
        after the watcher did. That means a short task came and went between
        two polls, and the result is still worth one notification."""
        created = parse_time(item.get("created_at"))
        return created is not None and created >= self.since - 5

    def scan(self, items, now):
        events = []
        for item in items:
            cid = item.get("id") or ""
            if not cid:
                continue
            executing = (item.get("execution_status") or "") in RUNNING
            failed = (item.get("sandbox_status") or "").upper() == "ERROR"
            was_running = self.running.get(cid)
            was_failed = self.errored.get(cid, False)
            self.running[cid], self.errored[cid] = executing, failed

            if executing:
                self.started.setdefault(cid, now)
                continue

            span = self.started.pop(cid, None)
            if was_running is None:
                # First sighting: learn the state and stay quiet, unless the
                # whole task happened between two polls of this watcher.
                if not failed and not self._born_during_watch(item):
                    continue
                if failed and not self._born_during_watch(item):
                    self.errored[cid] = True
                    continue
                events.append(self._event(item, None, now, failed))
                continue

            if failed and not was_failed:
                events.append(self._event(item, span, now, True))
            elif was_running and not failed:
                events.append(self._event(item, span, now, False))
        return events

    def _event(self, item, span, now, failed):
        title = item.get("title") or f"Conversation {(item.get('id') or '')[:5]}"
        lines = [title]
        if span:
            lines.append(f"Took {human(now - span)}")
        if failed:
            lines.append("Open the app for the error.")
        return {
            "title": "Task failed" if failed else "Task finished",
            "message": "\n".join(lines),
            "priority": 5 if failed else 3,
            "tags": ["rotating_light"] if failed else ["white_check_mark"],
        }


def log(text):
    stamp = datetime.now(timezone.utc).strftime("%H:%M:%S")
    print(f"{stamp} {text}", flush=True)


def read_config(path):
    """Reads a KEY=value file so the topic is not visible in `ps` args."""
    values = {}
    if not path:
        return values
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, _, value = line.partition("=")
                values[key.strip().upper()] = value.strip().strip('"').strip("'")
    except FileNotFoundError:
        log(f"config file not found: {path}")
    return values


def main():
    parser = argparse.ArgumentParser(description="Push OpenHands task results to ntfy.")
    parser.add_argument("--config", help="KEY=value file with SERVER, TOPIC and friends")
    parser.add_argument("--server", help="OpenHands server URL")
    parser.add_argument("--topic", help="ntfy topic")
    parser.add_argument("--ntfy", help="ntfy server")
    parser.add_argument("--token", help="OpenHands access token")
    parser.add_argument("--ntfy-token", help="ntfy access token")
    parser.add_argument("--interval", type=int, default=5, help="seconds")
    parser.add_argument("--once", action="store_true", help="scan once and exit")
    args = parser.parse_args()

    config = read_config(args.config)
    server = args.server or config.get("SERVER")
    topic = args.topic or config.get("TOPIC")
    ntfy = args.ntfy or config.get("NTFY") or "https://ntfy.sh"
    token = args.token or config.get("TOKEN") or ""
    ntfy_token = args.ntfy_token or config.get("NTFY_TOKEN") or ""
    interval = args.interval or int(config.get("INTERVAL") or 5)
    if not server or not topic:
        parser.error("--server and --topic are required (or set SERVER and TOPIC in --config)")

    server = server.rstrip("/")
    started = time.time()
    tracker = Tracker(started)
    scans = 0
    log(f"watching {server} every {interval}s -> {ntfy}/{topic}")

    while True:
        try:
            items = fetch_conversations(server, token)
        except (urllib.error.URLError, urllib.error.HTTPError, ValueError) as error:
            log(f"server unreachable: {error}")
            if args.once:
                return 1
            time.sleep(interval)
            continue

        scans += 1
        busy = sum(1 for item in items
                   if (item.get("execution_status") or "") in RUNNING)
        if scans % 15 == 0:
            log(f"alive: {len(items)} conversations, {busy} running")

        for event in tracker.scan(items, time.time()):
            try:
                publish(ntfy, topic, event["message"], event["title"],
                        event["priority"], event["tags"], ntfy_token)
                log(f"sent {event['title']}: {event['message'].splitlines()[0]}")
            except (urllib.error.URLError, urllib.error.HTTPError) as error:
                log(f"ntfy rejected the message: {error}")

        if args.once:
            log(f"scanned {len(items)} conversations")
            return 0
        time.sleep(interval)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
