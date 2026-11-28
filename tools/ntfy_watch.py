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


class Tracker:
    """Turns a stream of conversation snapshots into finished/failed events."""

    def __init__(self):
        self.running = {}
        self.errored = {}
        self.started = {}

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
                continue  # first sighting: learn the state, stay quiet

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


def main():
    parser = argparse.ArgumentParser(description="Push OpenHands task results to ntfy.")
    parser.add_argument("--server", required=True, help="OpenHands server URL")
    parser.add_argument("--topic", required=True, help="ntfy topic")
    parser.add_argument("--ntfy", default="https://ntfy.sh", help="ntfy server")
    parser.add_argument("--token", default="", help="OpenHands access token")
    parser.add_argument("--ntfy-token", default="", help="ntfy access token")
    parser.add_argument("--interval", type=int, default=20, help="seconds")
    args = parser.parse_args()

    server = args.server.rstrip("/")
    tracker = Tracker()
    log(f"watching {server} every {args.interval}s -> {args.ntfy}/{args.topic}")

    while True:
        try:
            items = fetch_conversations(server, args.token)
        except (urllib.error.URLError, urllib.error.HTTPError, ValueError) as error:
            log(f"server unreachable: {error}")
            time.sleep(args.interval)
            continue

        for event in tracker.scan(items, time.time()):
            try:
                publish(args.ntfy, args.topic, event["message"], event["title"],
                        event["priority"], event["tags"], args.ntfy_token)
                log(f"sent {event['title']}: {event['message'].splitlines()[0]}")
            except (urllib.error.URLError, urllib.error.HTTPError) as error:
                log(f"ntfy rejected the message: {error}")

        time.sleep(args.interval)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
