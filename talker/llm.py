"""DeepInfra chat client (OpenAI-compatible chat completions)."""

from __future__ import annotations

from typing import Optional

import httpx


class LLMError(Exception):
    """Raised when the chat model cannot produce a reply."""


class DeepInfra:
    def __init__(
        self,
        api_key: str,
        base_url: str,
        model: str,
        *,
        client: Optional[httpx.AsyncClient] = None,
        timeout: float = 30.0,
    ) -> None:
        self.api_key = (api_key or "").strip()
        self.base_url = base_url.rstrip("/")
        self.model = model
        self._client = client
        self._owns_client = client is None
        self._timeout = timeout

    def _http(self) -> httpx.AsyncClient:
        if self._client is None:
            self._client = httpx.AsyncClient(timeout=self._timeout)
        return self._client

    async def complete(
        self,
        messages: list[dict],
        *,
        temperature: float = 0.4,
        max_tokens: int = 400,
    ) -> str:
        if not self.api_key:
            raise LLMError("DEEPINFRA_API_KEY is not set on the talker host.")
        payload = {
            "model": self.model,
            "messages": messages,
            "temperature": temperature,
            "max_tokens": max_tokens,
            "stream": False,
        }
        try:
            response = await self._http().post(
                f"{self.base_url}/chat/completions",
                headers={"Authorization": f"Bearer {self.api_key}"},
                json=payload,
            )
        except httpx.HTTPError as error:
            raise LLMError(f"Could not reach DeepInfra: {error}") from error

        if response.status_code >= 400:
            raise LLMError(
                f"DeepInfra returned {response.status_code}: {response.text[:200]}"
            )
        try:
            data = response.json()
            content = data["choices"][0]["message"]["content"]
        except (ValueError, KeyError, IndexError, TypeError) as error:
            raise LLMError("DeepInfra returned an unexpected response.") from error
        return (content or "").strip()

    async def aclose(self) -> None:
        if self._owns_client and self._client is not None:
            await self._client.aclose()
            self._client = None
