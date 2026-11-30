import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from talker.config import DEFAULTS, load, read_config_file


def test_read_config_file(tmp_path):
    path = tmp_path / "c.env"
    path.write_text(
        "# comment\nDEEPINFRA_API_KEY=abc\nTALKER_PORT=9000\n\nNTFY_TOPIC=\"topic-x\"\n"
    )
    values = read_config_file(path)
    assert values["DEEPINFRA_API_KEY"] == "abc"
    assert values["TALKER_PORT"] == "9000"
    assert values["NTFY_TOPIC"] == "topic-x"


def test_env_overrides_file(tmp_path):
    path = tmp_path / "c.env"
    path.write_text("TALKER_CHAT_MODEL=from-file\n")
    cfg = load(path, environ={"TALKER_CHAT_MODEL": "from-env"})
    assert cfg.chat_model == "from-env"


def test_defaults_apply(tmp_path):
    cfg = load(None, environ={})
    assert cfg.chat_model == DEFAULTS["TALKER_CHAT_MODEL"]
    assert cfg.port == 8010
    assert cfg.openhands_url == "http://127.0.0.1:3000"


def test_state_paths(tmp_path):
    cfg = load(None, environ={"TALKER_STATE_DIR": str(tmp_path / "s")})
    assert cfg.db_path.name == "talker.sqlite3"
    assert cfg.memory_path.name == "memory.md"
    cfg.ensure_dirs()
    assert cfg.state_dir.exists()


def test_bad_port_falls_back(tmp_path):
    cfg = load(None, environ={"TALKER_PORT": "not-a-number"})
    assert cfg.port == 8010
