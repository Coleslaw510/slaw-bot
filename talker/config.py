"""Configuration for the talker service.

Values come from environment variables first, then an optional KEY=value file
(the systemd EnvironmentFile or a --config file), then built-in defaults.
Secrets only ever live in the environment or that root-owned file, never in the
repository or the iOS app.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping, Optional

DEFAULTS = {
    "DEEPINFRA_BASE_URL": "https://api.deepinfra.com/v1/openai",
    "TALKER_CHAT_MODEL": "meta-llama/Meta-Llama-3.1-8B-Instruct",
    "OPENHANDS_URL": "http://127.0.0.1:3000",
    "TALKER_STATE_DIR": "/var/lib/slawbot/talker",
    "TALKER_HOST": "0.0.0.0",
    "TALKER_PORT": "8010",
    "NTFY_SERVER": "https://ntfy.sh",
}


def read_config_file(path: str | Path | None) -> dict[str, str]:
    """Parse a KEY=value file. Blank lines and # comments are ignored."""
    values: dict[str, str] = {}
    if not path:
        return values
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, _, value = line.partition("=")
                values[key.strip().upper()] = value.strip().strip('"').strip("'")
    except FileNotFoundError:
        pass
    return values


@dataclass(frozen=True)
class Config:
    deepinfra_api_key: str = ""
    deepinfra_base_url: str = DEFAULTS["DEEPINFRA_BASE_URL"]
    chat_model: str = DEFAULTS["TALKER_CHAT_MODEL"]
    openhands_url: str = DEFAULTS["OPENHANDS_URL"]
    openhands_token: str = ""
    state_dir: Path = Path(DEFAULTS["TALKER_STATE_DIR"])
    host: str = DEFAULTS["TALKER_HOST"]
    port: int = int(DEFAULTS["TALKER_PORT"])
    ntfy_server: str = DEFAULTS["NTFY_SERVER"]
    ntfy_topic: str = ""
    ntfy_token: str = ""

    @property
    def db_path(self) -> Path:
        return self.state_dir / "talker.sqlite3"

    @property
    def memory_path(self) -> Path:
        return self.state_dir / "memory.md"

    def ensure_dirs(self) -> None:
        self.state_dir.mkdir(parents=True, exist_ok=True)


def load(
    config_path: str | Path | None = None,
    environ: Optional[Mapping[str, str]] = None,
) -> Config:
    env = os.environ if environ is None else environ
    file_values = read_config_file(config_path)

    def get(name: str) -> str:
        if env.get(name):
            return env[name]
        if file_values.get(name):
            return file_values[name]
        return DEFAULTS.get(name, "")

    try:
        port = int(get("TALKER_PORT") or DEFAULTS["TALKER_PORT"])
    except ValueError:
        port = int(DEFAULTS["TALKER_PORT"])

    return Config(
        deepinfra_api_key=get("DEEPINFRA_API_KEY").strip(),
        deepinfra_base_url=get("DEEPINFRA_BASE_URL").rstrip("/"),
        chat_model=get("TALKER_CHAT_MODEL"),
        openhands_url=get("OPENHANDS_URL").rstrip("/"),
        openhands_token=get("OPENHANDS_TOKEN").strip(),
        state_dir=Path(get("TALKER_STATE_DIR")),
        host=get("TALKER_HOST"),
        port=port,
        ntfy_server=get("NTFY_SERVER").rstrip("/"),
        ntfy_topic=get("NTFY_TOPIC").strip(),
        ntfy_token=get("NTFY_TOKEN").strip(),
    )
