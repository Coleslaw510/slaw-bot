"""Small, human-editable memory store for the single Slaw Bot user."""
from __future__ import annotations
import os
import re
import tempfile
from pathlib import Path

class MemoryStore:
    def __init__(self, path: Path) -> None:
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)

    def read(self) -> str:
        try:
            return self.path.read_text(encoding="utf-8").strip()
        except FileNotFoundError:
            return ""

    def write(self, content: str) -> str:
        content = content.strip()
        fd, temporary = tempfile.mkstemp(prefix=".memory-", dir=self.path.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                handle.write(content + ("\n" if content else ""))
                handle.flush()
                os.fsync(handle.fileno())
            os.chmod(temporary, 0o600)
            os.replace(temporary, self.path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
        return content

    def capture(self, message: str) -> bool:
        """Save only explicit memory requests or corrections, never normal chat."""
        text = " ".join((message or "").strip().split())
        match = re.match(r"^(?:remember(?: that)?|please remember(?: that)?|correction:?|actually,?)\s+(.+)$", text, re.IGNORECASE)
        if not match:
            return False
        fact = match.group(1).strip().rstrip(".")
        if not fact:
            return False
        current = self.read()
        line = f"- {fact}."
        if line.lower() in {item.strip().lower() for item in current.splitlines()}:
            return False
        heading = current or "# Slaw Bot memory"
        self.write(heading.rstrip() + "\n" + line)
        return True
