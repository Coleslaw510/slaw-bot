"""Publish a short push to ntfy. Stdlib only, matching tools/ntfy_watch.py."""

from __future__ import annotations

import json
import urllib.error
import urllib.request


def publish(
    server: str,
    topic: str,
    title: str,
    message: str,
    *,
    priority: int = 3,
    tags: list[str] | None = None,
    token: str = "",
    timeout: float = 15.0,
) -> None:
    """Post JSON to the ntfy server root, with the topic in the body.

    Posting JSON to /{topic} would show the JSON as raw text, so use the root.
    """
    if not topic:
        raise ValueError("ntfy topic is empty")
    url = server.rstrip("/") + "/"
    payload = {
        "topic": topic,
        "title": title,
        "message": message,
        "priority": priority,
        "tags": tags or [],
    }
    data = json.dumps(payload).encode()
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, data=data, headers=headers, method="POST")
    with urllib.request.urlopen(request, timeout=timeout) as response:
        response.read()
