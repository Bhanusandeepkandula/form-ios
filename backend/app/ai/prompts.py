"""Versioned prompt files in /prompts. Each file has a front matter block with id and version."""
from __future__ import annotations

from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path


@dataclass(frozen=True)
class Prompt:
    id: str
    version: str
    text: str


@lru_cache(maxsize=16)
def load_prompt(prompts_dir: str, name: str) -> Prompt:
    raw = (Path(prompts_dir) / f"{name}.md").read_text(encoding="utf-8")
    meta: dict[str, str] = {}
    body = raw
    if raw.startswith("---"):
        _, front, body = raw.split("---", 2)
        for line in front.strip().splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                meta[k.strip()] = v.strip()
    if "version" not in meta:
        raise ValueError(f"prompt {name} has no version")
    return Prompt(id=meta.get("id", name), version=meta["version"], text=body.strip())
