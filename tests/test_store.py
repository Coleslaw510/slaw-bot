import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from talker.store import Store


def test_chat_log_roundtrip(tmp_path):
    store = Store(tmp_path / "db.sqlite3")
    store.log_message("user", "hello")
    store.log_message("assistant", "hi")
    messages = store.recent_messages()
    assert [m["role"] for m in messages] == ["user", "assistant"]
    assert messages[0]["content"] == "hello"
    store.close()


def test_tasks_lifecycle(tmp_path):
    store = Store(tmp_path / "db.sqlite3")
    task_id = store.add_task(prompt="p", title="T", conversation_id="c1")
    assert store.active_tasks()[0]["id"] == task_id
    store.update_task(task_id, status="finished")
    assert store.active_tasks() == []
    assert store.recent_tasks()[0]["status"] == "finished"
    assert [t["id"] for t in store.unnotified_finished()] == [task_id]
    store.close()


def test_schedules(tmp_path):
    store = Store(tmp_path / "db.sqlite3")
    store.add_schedule("check build", time.time() - 1)
    store.add_schedule("later", time.time() + 3600)
    due = store.due_schedules()
    assert len(due) == 1
    assert due[0]["question"] == "check build"
    store.mark_schedule_fired(due[0]["id"])
    assert store.due_schedules() == []
    store.close()
