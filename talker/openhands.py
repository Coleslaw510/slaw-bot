"""Minimal OpenHands V1 client for the talker.

Only the endpoints the talker needs: start a conversation with a task prompt,
read conversation status, and read the newest events for a summary.
"""

from __future__ import annotations

from typing import Any, Optional

import httpx


class OpenHandsError(Exception):
    """Raised when the OpenHands server rejects a call or is unreachable."""


class OpenHands:
    def __init__(
        self,
        base_url: str,
        token: str = "",
        *,
        client: Optional[httpx.AsyncClient] = None,
        timeout: float = 30.0,
    ) -> None:
        self.base_url = base_url.rstrip("/")
        self.token = (token or "").strip()
        self._client = client
        self._owns_client = client is None
        self._timeout = timeout

    def _http(self) -> httpx.AsyncClient:
        if self._client is None:
            self._client = httpx.AsyncClient(timeout=self._timeout)
        return self._client

    def _headers(self) -> dict[str, str]:
        headers = {"Accept": "application/json"}
        if self.token:
            headers["Authorization"] = f"Bearer {self.token}"
        return headers

    async def _request(self, method: str, path: str, **kwargs: Any) -> Any:
        try:
            response = await self._http().request(
                method, f"{self.base_url}{path}", headers=self._headers(), **kwargs
            )
        except httpx.HTTPError as error:
            raise OpenHandsError(f"Could not reach OpenHands: {error}") from error
        if response.status_code >= 400:
            raise OpenHandsError(
                f"OpenHands returned {response.status_code}: {response.text[:200]}"
            )
        if not response.content:
            return None
        try:
            return response.json()
        except ValueError:
            return None

    async def create_conversation(
        self, title: str, prompt: str, model: Optional[str] = None
    ) -> dict:
        body: dict[str, Any] = {}
        if title.strip():
            body["title"] = title.strip()
        if model:
            body["llm_model"] = model
        body["initial_message"] = {
            "role": "user",
            "content": [{"type": "text", "text": prompt.strip()}],
            "run": True,
        }
        result = await self._request("POST", "/api/v1/app-conversations", json=body)
        if not isinstance(result, dict):
            raise OpenHandsError("OpenHands did not return a start task.")
        return result

    async def start_task(self, task_id: str) -> Optional[dict]:
        result = await self._request(
            "GET",
            "/api/v1/app-conversations/start-tasks",
            params={"ids": task_id},
        )
        if isinstance(result, list):
            return next((item for item in result if item), None)
        return None

    async def search_conversations(self, limit: int = 100) -> list[dict]:
        result = await self._request(
            "GET",
            "/api/v1/app-conversations/search",
            params={"limit": min(limit, 100), "sort_order": "UPDATED_AT_DESC"},
        )
        if isinstance(result, list):
            return result
        if isinstance(result, dict):
            return result.get("items", [])
        return []

    async def conversation(self, conversation_id: str) -> Optional[dict]:
        result = await self._request(
            "GET",
            "/api/v1/app-conversations",
            params={"ids": conversation_id},
        )
        if isinstance(result, list):
            return next((item for item in result if item), None)
        return None

    async def recent_events(self, conversation_id: str, limit: int = 30) -> list[dict]:
        result = await self._request(
            "GET",
            f"/api/v1/conversation/{conversation_id}/events/search",
            params={"limit": limit},
        )
        if isinstance(result, dict):
            return result.get("items", [])
        if isinstance(result, list):
            return result
        return []

    async def aclose(self) -> None:
        if self._owns_client and self._client is not None:
            await self._client.aclose()
            self._client = None
