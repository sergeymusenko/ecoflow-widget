"""Config and state file locations, atomic JSON I/O."""

from __future__ import annotations

import json
import os
import tempfile
from pathlib import Path
from typing import Any, Dict

APP = "ecoflow-river"


def _config_dir() -> Path:
    base = Path.home() / ".config"
    if os.environ.get("XDG_CONFIG_HOME"):
        base = Path(os.environ["XDG_CONFIG_HOME"])
    return base / APP


def _state_dir() -> Path:
    base = Path(f"/run/user/{os.getuid()}")
    if os.environ.get("XDG_RUNTIME_DIR"):
        base = Path(os.environ["XDG_RUNTIME_DIR"])
    return base / APP


CONFIG_FILE = _config_dir() / "config.json"
DEVICES_FILE = _state_dir() / "devices.json"


def write_json_atomic(path: Path, data: Dict[str, Any], mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=".tmp-")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        os.chmod(tmp, mode)
        os.replace(tmp, str(path))
    except BaseException:
        Path(tmp).unlink()
        raise


def load_config() -> Dict[str, Any]:
    try:
        return json.loads(CONFIG_FILE.read_text())
    except FileNotFoundError:
        return {}


def config_stamp() -> float:
    """Modification time of the config file (0 if missing), for cheap change checks."""
    try:
        return CONFIG_FILE.stat().st_mtime
    except FileNotFoundError:
        return 0.0


def save_config(cfg: Dict[str, Any]) -> None:
    # user_id lets anyone nearby talk to the station: keep it private
    write_json_atomic(CONFIG_FILE, cfg, mode=0o600)
