"""The conversational core: decide between a chat reply and real work.

The model is asked for a small JSON object so one call covers both cases:

    {"reply": "1-3 sentence answer", "task": null | {"title": "...", "prompt": "..."}}

If the model does not return usable JSON, the whole text is used as the reply
and no task is started, so a model quirk never loses the user's message.
"""

from __future__ import annotations

import asyncio
import json
import re
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Optional

from .llm import DeepInfra, LLMError
from .openhands import OpenHands, OpenHandsError
from .store import Store

SYSTEM_PROMPT = """You are Slaw, a calm voice assistant for one user. You answer \
briefly and naturally, in one to three short sentences. You never use lists or \
markdown in your spoken reply.

You can also hand real work to an OpenHands coding agent. If the user asks you \
to build, fix, change, research, or produce something that takes real work, set \
"task" to a clear, self-contained prompt the agent can start from, and make \
"reply" a short spoken confirmation such as "On it, I'll get that started." The \
agent runs in the background; you do not wait for it.

If the user is only chatting, asking a question you can answer yourself, or \
asking how a running task is going, set "task" to null. For status questions, \
use the TASKS section to answer in plain English.

Return ONLY a JSON object with keys "reply" (string) and "task" (null or an \
object with "title" and "prompt"). No prose outside the JSON.

Memory about the user (may be empty):
{memory}

Current time: {now}

TASKS:
{tasks}
"""


@dataclass
class TurnResult:
    reply: str
    task_started: bool = False
    conversation_id: str = ""
    task_id: Optional[int] = None


def _extract_json(text: str) -> Optional[dict]:
    text = text.strip()
    if not text:
        return None
    try:
        parsed = json.loads(text)
        return parsed if isinstance(parsed, dict) else None
    except ValueError:
        pass
    match = re.search(r"\{.*\}", text, re.DOTALL)
    if not match:
        return None
    try:
        parsed = json.loads(match.group(0))
        return parsed if isinstance(parsed, dict) else None
    except ValueError:
        return None


START_TASK_TIMEOUT_SECONDS = 15.0
START_TASK_POLL_SECONDS = 0.25

STATUS_WORDS = {
    "running": "working on it",
    "waiting_for_confirmation": "waiting for your confirmation",
    "finished": "finished",
    "idle": "idle",
    "error": "hit an error",
    "stuck": "stuck",
    "paused": "paused",
    "stopped": "stopped",
}


def describe_conversation(conversation: dict) -> str:
    execution = (conversation.get("execution_status") or "").lower()
    sandbox = (conversation.get("sandbox_status") or "").upper()
    if sandbox == "ERROR":
        return "hit an error"
    if execution in STATUS_WORDS:
        return STATUS_WORDS[execution]
    if sandbox in ("RUNNING", "STARTING"):
        return "starting up"
    if sandbox in ("MISSING", ""):
        return "closed"
    return execution or "unknown"


class Brain:
    def __init__(
        self,
        llm: DeepInfra,
        openhands: OpenHands,
        store: Store,
        memory_provider=None,
        memory_writer=None,
    ) -> None:
        self.llm = llm
        self.openhands = openhands
        self.store = store
        self._memory_provider = memory_provider or (lambda: "")
        self._memory_writer = memory_writer

    async def _poll_start_task(self, start_task_id: str) -> Optional[dict]:
        """Wait for OpenHands to attach an app conversation to its start task."""
        deadline = asyncio.get_running_loop().time() + START_TASK_TIMEOUT_SECONDS
        latest: Optional[dict] = None
        while True:
            latest = await self.openhands.start_task(start_task_id)
            if latest and latest.get("app_conversation_id"):
                return latest
            if latest and latest.get("status") == "ERROR":
                return latest
            if asyncio.get_running_loop().time() >= deadline:
                return latest
            await asyncio.sleep(START_TASK_POLL_SECONDS)

    async def refresh_task(self, task: dict) -> dict:
        """Resolve a delayed start task and refresh its live conversation status."""
        task = dict(task)
        conversation_id = task.get("conversation_id") or ""
        if not conversation_id and task.get("start_task_id"):
            start = await self._poll_start_task(task["start_task_id"])
            conversation_id = (start or {}).get("app_conversation_id") or ""
            if conversation_id:
                self.store.update_task(task["id"], conversation_id=conversation_id)
                task["conversation_id"] = conversation_id
            elif (start or {}).get("status") == "ERROR":
                self.store.update_task(task["id"], status="failed")
                task["status"] = "failed"
        if conversation_id:
            conversation = await self.openhands.conversation(conversation_id)
            if conversation:
                note = describe_conversation(conversation)
                mapped = self._map_status(conversation)
                if mapped != task.get("status") or note != task.get("last_note"):
                    self.store.update_task(task["id"], status=mapped, last_note=note)
                task["status"] = mapped
                task["last_note"] = note
        return task

    async def _task_lines(self, refresh: bool = False) -> list[str]:
        tasks = self.store.active_tasks() or []
        if not tasks:
            recent = self.store.recent_tasks(limit=3)
            tasks = [task for task in recent if task["status"] in ("finished", "failed")]
        lines: list[str] = []
        for task in tasks:
            title = task.get("title") or task.get("prompt", "")[:60]
            status = task.get("status", "unknown")
            if refresh:
                try:
                    task = await self.refresh_task(task)
                    status = task.get("status", status)
                except OpenHandsError:
                    status = task.get("status", status)
            lines.append(f"- {title}: {status}")
        return lines

    @staticmethod
    def _map_status(conversation: dict) -> str:
        execution = (conversation.get("execution_status") or "").lower()
        sandbox = (conversation.get("sandbox_status") or "").upper()
        if sandbox == "ERROR" or execution == "error":
            return "failed"
        if execution in ("running", "waiting_for_confirmation"):
            return "running"
        if sandbox in ("STARTING", "WAITING_FOR_SANDBOX"):
            return "starting"
        if execution in ("finished", "idle", "stuck", "stopped", "paused"):
            return "finished" if execution in ("finished", "idle") else "failed"
        if sandbox in ("RUNNING",):
            return "running"
        return "finished"

    async def _start_task(self, title: str, prompt: str) -> tuple[int, str]:
        start = await self.openhands.create_conversation(title, prompt)
        conversation_id = start.get("app_conversation_id") or ""
        start_task_id = start.get("id") or ""
        if not conversation_id and start_task_id and start.get("status") != "ERROR":
            resolved = await self._poll_start_task(start_task_id)
            conversation_id = (resolved or {}).get("app_conversation_id") or ""
            if (resolved or {}).get("status") == "ERROR":
                start = resolved or start
        status = "starting"
        if start.get("status") == "ERROR":
            status = "failed"
        task_id = self.store.add_task(
            prompt=prompt,
            title=title,
            conversation_id=conversation_id,
            start_task_id=start_task_id,
            status=status,
        )
        return task_id, conversation_id

    async def turn(self, user_text: str) -> TurnResult:
        user_text = (user_text or "").strip()
        if not user_text:
            return TurnResult(reply="I did not catch that.")
        if self._memory_writer is not None:
            self._memory_writer.capture(user_text)

        task_lines = await self._task_lines(refresh=True)
        system = SYSTEM_PROMPT.format(
            memory=self._memory_provider() or "(empty)",
            now=datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
            tasks="\n".join(task_lines) if task_lines else "(none)",
        )
        messages = [{"role": "system", "content": system}]
        for entry in self.store.recent_messages(limit=8):
            messages.append({"role": entry["role"], "content": entry["content"]})
        messages.append({"role": "user", "content": user_text})

        try:
            raw = await self.llm.complete(messages)
        except LLMError as error:
            return TurnResult(reply=f"My chat model is not answering: {error}")

        self.store.log_message("user", user_text)
        parsed = _extract_json(raw)
        reply = ""
        task = None
        if parsed:
            reply = str(parsed.get("reply") or "").strip()
            candidate = parsed.get("task")
            if isinstance(candidate, dict):
                task = candidate
        if not reply:
            reply = raw.strip() or "I'm not sure what to say."

        if task and (task.get("prompt") or "").strip():
            title = str(task.get("title") or "").strip() or "Talker task"
            prompt = str(task["prompt"]).strip()
            try:
                task_id, conversation_id = await self._start_task(title, prompt)
            except OpenHandsError as error:
                self.store.log_message("assistant", reply)
                return TurnResult(
                    reply=f"I could not start that task: {error}",
                    task_started=False,
                )
            self.store.log_message("assistant", reply)
            return TurnResult(
                reply=reply,
                task_started=True,
                conversation_id=conversation_id,
                task_id=task_id,
            )

        self.store.log_message("assistant", reply)
        return TurnResult(reply=reply)
