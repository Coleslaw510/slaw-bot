"""Shared test fixtures. Real HTTP transports are faked so the talker's own
logic runs for real; nothing inside the talker is mocked."""

from __future__ import annotations

import json
import sys
from pathlib import Path

import httpx
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from talker.brain import Brain  # noqa: E402
from talker.config import Config  # noqa: E402
from talker.llm import DeepInfra  # noqa: E402
from talker.memory import MemoryStore  # noqa: E402
from talker.openhands import OpenHands  # noqa: E402
from talker.store import Store  # noqa: E402


class FakeTransport(httpx.AsyncBaseTransport):
    """Routes requests to handler callables keyed by (method, path suffix)."""

    def __init__(self, routes):
        self.routes = routes
        self.calls: list[httpx.Request] = []

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        self.calls.append(request)
        path = request.url.path
        for (method, suffix), handler in self.routes.items():
            if request.method == method and path.endswith(suffix):
                return handler(request)
        return httpx.Response(404, json={"detail": f"no route for {request.method} {path}"})


@pytest.fixture
def tmp_config(tmp_path) -> Config:
    return Config(
        deepinfra_api_key="test-key",
        deepinfra_base_url="https://api.deepinfra.com/v1/openai",
        chat_model="test-model",
        openhands_url="http://oh.test:3000",
        state_dir=tmp_path / "state",
        ntfy_topic="slawbot-test",
    )


@pytest.fixture
def store(tmp_config) -> Store:
    tmp_config.ensure_dirs()
    s = Store(tmp_config.db_path)
    yield s
    s.close()


def make_services(tmp_config, routes):
    """Build real talker objects wired to a fake HTTP transport."""
    transport = FakeTransport(routes)
    client = httpx.AsyncClient(transport=transport)
    llm = DeepInfra(
        tmp_config.deepinfra_api_key,
        tmp_config.deepinfra_base_url,
        tmp_config.chat_model,
        client=client,
    )
    openhands = OpenHands(tmp_config.openhands_url, "", client=client)
    store = Store(tmp_config.db_path)
    memory = MemoryStore(tmp_config.memory_path)
    brain = Brain(llm, openhands, store, memory_provider=memory.read, memory_writer=memory)
    services = {
        "config": tmp_config,
        "store": store,
        "memory": memory,
        "llm": llm,
        "openhands": openhands,
        "brain": brain,
        "_transport": transport,
        "_client": client,
    }
    return services
