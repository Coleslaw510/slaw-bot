import sys
from pathlib import Path

import httpx
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from talker.llm import DeepInfra, LLMError


def _llm(handler):
    return DeepInfra(
        "key",
        "https://api.deepinfra.com/v1/openai",
        "model-x",
        client=httpx.AsyncClient(transport=httpx.MockTransport(handler)),
    )


@pytest.mark.asyncio
async def test_complete_returns_content():
    def handler(request):
        assert request.headers["authorization"] == "Bearer key"
        return httpx.Response(200, json={"choices": [{"message": {"content": " hi "}}]})

    reply = await _llm(handler).complete([{"role": "user", "content": "hi"}])
    assert reply == "hi"


@pytest.mark.asyncio
async def test_complete_without_key_raises():
    llm = DeepInfra("", "https://x", "m")
    with pytest.raises(LLMError):
        await llm.complete([{"role": "user", "content": "hi"}])


@pytest.mark.asyncio
async def test_http_error_raises():
    def handler(request):
        return httpx.Response(401, text="no")

    with pytest.raises(LLMError):
        await _llm(handler).complete([{"role": "user", "content": "hi"}])


@pytest.mark.asyncio
async def test_bad_shape_raises():
    def handler(request):
        return httpx.Response(200, json={"unexpected": True})

    with pytest.raises(LLMError):
        await _llm(handler).complete([{"role": "user", "content": "hi"}])
