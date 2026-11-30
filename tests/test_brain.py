import json
import sys
from pathlib import Path

import httpx
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tests.conftest import make_services


def _llm_reply(payload: dict):
    def handler(request):
        return httpx.Response(
            200, json={"choices": [{"message": {"content": json.dumps(payload)}}]}
        )

    return handler


def _oh_start(conversation_id="conv123", status="WORKING"):
    def handler(request):
        return httpx.Response(
            200,
            json={
                "id": "task-abc",
                "status": status,
                "app_conversation_id": conversation_id,
            },
        )

    return handler


def _oh_search(items):
    def handler(request):
        return httpx.Response(200, json={"items": items})

    return handler


@pytest.mark.asyncio
async def test_chat_reply_without_task(tmp_config):
    services = make_services(
        tmp_config,
        {
            ("POST", "/chat/completions"): _llm_reply(
                {"reply": "It is sunny today.", "task": None}
            ),
        },
    )
    result = await services["brain"].turn("how is the weather?")
    assert result.reply == "It is sunny today."
    assert result.task_started is False
    services["store"].close()


@pytest.mark.asyncio
async def test_task_decision_starts_conversation(tmp_config):
    services = make_services(
        tmp_config,
        {
            ("POST", "/chat/completions"): _llm_reply(
                {
                    "reply": "On it.",
                    "task": {"title": "Fix login", "prompt": "Fix the login bug."},
                }
            ),
            ("POST", "/api/v1/app-conversations"): _oh_start("convXYZ"),
            ("GET", "/api/v1/app-conversations"): _oh_search([]),
        },
    )
    result = await services["brain"].turn("please fix the login bug")
    assert result.reply == "On it."
    assert result.task_started is True
    assert result.conversation_id == "convXYZ"
    tasks = services["store"].recent_tasks()
    assert tasks[0]["prompt"] == "Fix the login bug."
    assert tasks[0]["status"] == "starting"
    services["store"].close()



@pytest.mark.asyncio
async def test_explicit_memory_request_is_captured(tmp_config):
    services = make_services(
        tmp_config,
        {("POST", "/chat/completions"): _llm_reply({"reply": "Got it.", "task": None})},
    )
    await services["brain"].turn("remember that I prefer short answers")
    assert "I prefer short answers." in services["memory"].read()
    services["store"].close()

@pytest.mark.asyncio
async def test_non_json_reply_is_used_verbatim(tmp_config):
    def handler(request):
        return httpx.Response(
            200, json={"choices": [{"message": {"content": "plain words"}}]}
        )

    services = make_services(tmp_config, {("POST", "/chat/completions"): handler})
    result = await services["brain"].turn("hi")
    assert result.reply == "plain words"
    assert result.task_started is False
    services["store"].close()


@pytest.mark.asyncio
async def test_llm_failure_is_graceful(tmp_config):
    def handler(request):
        return httpx.Response(500, text="down")

    services = make_services(tmp_config, {("POST", "/chat/completions"): handler})
    result = await services["brain"].turn("hi")
    assert "not answering" in result.reply
    assert result.task_started is False
    services["store"].close()


@pytest.mark.asyncio
async def test_openhands_failure_does_not_start_task(tmp_config):
    def fail(request):
        return httpx.Response(500, text="nope")

    services = make_services(
        tmp_config,
        {
            ("POST", "/chat/completions"): _llm_reply(
                {"reply": "On it.", "task": {"title": "X", "prompt": "Do it."}}
            ),
            ("POST", "/api/v1/app-conversations"): fail,
            ("GET", "/api/v1/app-conversations"): _oh_search([]),
        },
    )
    result = await services["brain"].turn("do the thing")
    assert result.task_started is False
    assert "could not start" in result.reply.lower()
    services["store"].close()

@pytest.mark.asyncio
async def test_task_start_polls_until_conversation_id_is_available(tmp_config):
    start_task_calls = {"count": 0}
    def start_task(request):
        start_task_calls["count"] += 1
        if start_task_calls["count"] == 1:
            return httpx.Response(200, json=[{"id": "task-abc", "status": "WORKING"}])
        return httpx.Response(
            200,
            json=[{"id": "task-abc", "status": "WORKING", "app_conversation_id": "conv-late"}],
        )
    services = make_services(
        tmp_config,
        {
            ("POST", "/chat/completions"): _llm_reply(
                {"reply": "On it.", "task": {"title": "Delayed", "prompt": "Do it."}}
            ),
            ("POST", "/api/v1/app-conversations"): lambda request: httpx.Response(
                200, json={"id": "task-abc", "status": "WORKING"}
            ),
            ("GET", "/api/v1/app-conversations/start-tasks"): start_task,
        },
    )
    result = await services["brain"].turn("do it")
    assert result.conversation_id == "conv-late"
    assert start_task_calls["count"] == 2
    assert services["store"].recent_tasks()[0]["conversation_id"] == "conv-late"
    services["store"].close()
