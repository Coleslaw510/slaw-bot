import sys
from pathlib import Path

import httpx
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from talker.openhands import OpenHands, OpenHandsError


def _oh(handler, token=""):
    return OpenHands(
        "http://oh.test:3000",
        token,
        client=httpx.AsyncClient(transport=httpx.MockTransport(handler)),
    )


@pytest.mark.asyncio
async def test_create_conversation_posts_prompt():
    seen = {}

    def handler(request):
        import json

        seen["body"] = json.loads(request.content)
        seen["auth"] = request.headers.get("authorization")
        return httpx.Response(200, json={"id": "task1", "status": "WORKING"})

    result = await _oh(handler, token="tok").create_conversation("T", "Do the thing")
    assert result["id"] == "task1"
    assert seen["auth"] == "Bearer tok"
    assert seen["body"]["initial_message"]["content"][0]["text"] == "Do the thing"
    assert seen["body"]["initial_message"]["run"] is True


@pytest.mark.asyncio
async def test_search_returns_items():
    def handler(request):
        return httpx.Response(200, json={"items": [{"id": "a"}, {"id": "b"}]})

    items = await _oh(handler).search_conversations()
    assert [item["id"] for item in items] == ["a", "b"]


@pytest.mark.asyncio
async def test_start_task_picks_first_non_null():
    def handler(request):
        return httpx.Response(200, json=[None, {"id": "t2", "status": "READY"}])

    task = await _oh(handler).start_task("t2")
    assert task["id"] == "t2"


@pytest.mark.asyncio
async def test_error_status_raises():
    def handler(request):
        return httpx.Response(500, text="boom")

    with pytest.raises(OpenHandsError):
        await _oh(handler).search_conversations()
