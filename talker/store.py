"""SQLite persistence for the talker: tasks, schedules and the chat log.

One user, so no row ownership. The schema is created on first open and is safe
to call repeatedly.
"""

from __future__ import annotations

import sqlite3
import time
from pathlib import Path
from typing import Optional

SCHEMA = """
CREATE TABLE IF NOT EXISTS tasks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    conversation_id TEXT,
    start_task_id TEXT,
    prompt TEXT NOT NULL,
    title TEXT,
    status TEXT NOT NULL DEFAULT 'starting',
    last_note TEXT,
    created_at REAL NOT NULL,
    updated_at REAL NOT NULL,
    notified INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS schedules (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    question TEXT NOT NULL,
    due_at REAL NOT NULL,
    fired INTEGER NOT NULL DEFAULT 0,
    created_at REAL NOT NULL
);

CREATE TABLE IF NOT EXISTS chat_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    role TEXT NOT NULL,
    content TEXT NOT NULL,
    created_at REAL NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_tasks_status ON tasks(status);
CREATE INDEX IF NOT EXISTS idx_schedules_due ON schedules(fired, due_at);
"""


class Store:
    def __init__(self, path: Path) -> None:
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._conn = sqlite3.connect(self.path, check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._conn.executescript(SCHEMA)
        self._conn.commit()

    def close(self) -> None:
        self._conn.close()

    # -- chat log ---------------------------------------------------------
    def log_message(self, role: str, content: str, at: Optional[float] = None) -> None:
        self._conn.execute(
            "INSERT INTO chat_log (role, content, created_at) VALUES (?, ?, ?)",
            (role, content, at if at is not None else time.time()),
        )
        self._conn.commit()

    def recent_messages(self, limit: int = 12) -> list[dict]:
        rows = self._conn.execute(
            "SELECT role, content, created_at FROM chat_log ORDER BY id DESC LIMIT ?",
            (limit,),
        ).fetchall()
        return [dict(row) for row in reversed(rows)]

    # -- tasks ------------------------------------------------------------
    def add_task(
        self,
        prompt: str,
        title: str = "",
        conversation_id: str = "",
        start_task_id: str = "",
        status: str = "starting",
    ) -> int:
        now = time.time()
        cursor = self._conn.execute(
            "INSERT INTO tasks (conversation_id, start_task_id, prompt, title, status,"
            " created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
            (conversation_id, start_task_id, prompt, title, status, now, now),
        )
        self._conn.commit()
        return int(cursor.lastrowid)

    def update_task(self, task_id: int, **fields) -> None:
        if not fields:
            return
        fields["updated_at"] = time.time()
        columns = ", ".join(f"{key} = ?" for key in fields)
        values = list(fields.values()) + [task_id]
        self._conn.execute(f"UPDATE tasks SET {columns} WHERE id = ?", values)
        self._conn.commit()

    def task(self, task_id: int) -> Optional[dict]:
        row = self._conn.execute("SELECT * FROM tasks WHERE id = ?", (task_id,)).fetchone()
        return dict(row) if row else None

    def active_tasks(self) -> list[dict]:
        rows = self._conn.execute(
            "SELECT * FROM tasks WHERE status IN ('starting', 'running')"
            " ORDER BY created_at ASC"
        ).fetchall()
        return [dict(row) for row in rows]

    def recent_tasks(self, limit: int = 10) -> list[dict]:
        rows = self._conn.execute(
            "SELECT * FROM tasks ORDER BY id DESC LIMIT ?", (limit,)
        ).fetchall()
        return [dict(row) for row in rows]

    def unnotified_finished(self) -> list[dict]:
        rows = self._conn.execute(
            "SELECT * FROM tasks WHERE status IN ('finished', 'failed') AND notified = 0"
            " ORDER BY id ASC"
        ).fetchall()
        return [dict(row) for row in rows]

    # -- schedules --------------------------------------------------------
    def add_schedule(self, question: str, due_at: float) -> int:
        cursor = self._conn.execute(
            "INSERT INTO schedules (question, due_at, created_at) VALUES (?, ?, ?)",
            (question, due_at, time.time()),
        )
        self._conn.commit()
        return int(cursor.lastrowid)

    def due_schedules(self, now: Optional[float] = None) -> list[dict]:
        rows = self._conn.execute(
            "SELECT * FROM schedules WHERE fired = 0 AND due_at <= ? ORDER BY due_at ASC",
            (now if now is not None else time.time(),),
        ).fetchall()
        return [dict(row) for row in rows]

    def mark_schedule_fired(self, schedule_id: int) -> None:
        self._conn.execute("UPDATE schedules SET fired = 1 WHERE id = ?", (schedule_id,))
        self._conn.commit()
