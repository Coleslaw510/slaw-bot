import json
import sys
from pathlib import Path

import httpx
import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from talker.app import create_app
from tests.conftest import make_services


def _client(services):
    app = create_app(config=services["config"], services=services)
    return TestClient(app)


def test_health_reports_key_state(tmp_config):
    services = make_services(tmp_config, {})
    with _client(services) as client:
        body = client.get("/health").json()
        assert body["ok"] is True
        assert body["deepinfra_key_set"] is True
        assert body["chat_model"] == "test-model"


def test_chat_endpoint(tmp_config):
    def llm(request):
        return httpx.Response(
            200,
            json={
                "choices": [
                    {"message": {"content": json.dumps({"reply": "Hello.", "task": None})}}
                ]
            },
        )

    services = make_services(tmp_config, {("POST", "/chat/completions"): llm})
    with _client(services) as client:
        body = client.post("/chat", json={"message": "hi"}).json()
        assert body["reply"] == "Hello."
        assert body["task_started"] is False


def test_tasks_endpoint_refreshes_status(tmp_config):
    def llm(request):
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "message": {
                            "content": json.dumps(
                                {
                                    "reply": "On it.",
                                    "task": {"title": "T", "prompt": "Do it."},
                                }
                            )
                        }
                    }
                ]
            },
        )

    def start(request):
        return httpx.Response(
            200,
            json={"id": "task-1", "status": "WORKING", "app_conversation_id": "conv1"},
        )

    def conversation(request):
        return httpx.Response(
            200,
            json=[
                {
                    "id": "conv1",
                    "execution_status": "running",
                    "sandbox_status": "RUNNING",
                }
            ],
        )

    def search(request):
        return httpx.Response(200, json={"items": []})

    services = make_services(
        tmp_config,
        {
            ("POST", "/chat/completions"): llm,
            ("POST", "/api/v1/app-conversations"): start,
            ("GET", "/api/v1/app-conversations"): conversation,
            ("GET", "/api/v1/app-conversations/search"): search,
        },
    )
    with _client(services) as client:
        client.post("/chat", json={"message": "do it"})
        tasks = client.get("/tasks").json()
        assert tasks[0]["status"] == "running"
        assert tasks[0]["conversation_id"] == "conv1"



def test_memory_roundtrip(tmp_config):
    services = make_services(tmp_config, {})
    with _client(services) as client:
        assert client.get("/memory").json() == {"content": ""}
        response = client.put("/memory", json={"content": "# Slaw Bot memory\n- Cole prefers concise replies."})
        assert response.json()["content"].endswith("concise replies.")
        assert client.get("/memory").json()["content"].startswith("# Slaw Bot memory")

def test_index_page_served(tmp_config):
    services = make_services(tmp_config, {})
    with _client(services) as client:
        page = client.get("/")
        assert page.status_code == 200
        assert "Slaw Talker" in page.text
