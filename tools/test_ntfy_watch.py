import importlib.util
import time
import unittest
from datetime import datetime, timezone
from pathlib import Path

WATCHER = Path(__file__).with_name("ntfy_watch.py")
spec = importlib.util.spec_from_file_location("ntfy_watch", WATCHER)
watcher = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watcher)


def iso(timestamp):
    return datetime.fromtimestamp(timestamp, timezone.utc).isoformat().replace("+00:00", "Z")


def item(cid, status, sandbox="RUNNING", created=None, title="Jarvis"):
    return {"id": cid, "title": title, "execution_status": status,
            "sandbox_status": sandbox, "created_at": iso(created or time.time())}


class TrackerTests(unittest.TestCase):
    def setUp(self):
        self.now = time.time()
        self.tracker = watcher.Tracker(self.now)

    def test_old_finished_conversations_stay_quiet(self):
        old = item("old", None, sandbox="MISSING", created=self.now - 3600)
        self.assertEqual(self.tracker.scan([old], self.now), [])

    def test_running_then_finished_notifies_once(self):
        running = item("run", "running", created=self.now)
        self.assertEqual(self.tracker.scan([running], self.now + 5), [])
        events = self.tracker.scan([item("run", "finished", created=self.now)], self.now + 40)
        self.assertEqual(len(events), 1)
        self.assertIn("finished", events[0]["title"])
        self.assertIn("Took", events[0]["message"])
        self.assertEqual(self.tracker.scan([item("run", "finished", created=self.now)], self.now + 45), [])

    def test_task_finishing_between_polls_still_notifies(self):
        blink = item("blink", "finished", created=self.now + 60)
        events = self.tracker.scan([blink], self.now + 70)
        self.assertEqual(len(events), 1)
        self.assertEqual(self.tracker.scan([blink], self.now + 80), [])

    def test_sandbox_error_notifies_as_failure(self):
        broken = item("bad", None, sandbox="ERROR", created=self.now + 90)
        events = self.tracker.scan([broken], self.now + 95)
        self.assertEqual(len(events), 1)
        self.assertEqual(events[0]["priority"], 5)
        self.assertEqual(self.tracker.scan([broken], self.now + 100), [])

    def test_waiting_for_confirmation_counts_as_running(self):
        waiting = item("ask", "waiting_for_confirmation", created=self.now)
        self.assertEqual(self.tracker.scan([waiting], self.now + 5), [])
        events = self.tracker.scan([item("ask", "finished", created=self.now)], self.now + 30)
        self.assertEqual(len(events), 1)


if __name__ == "__main__":
    unittest.main()
