"""Wrap untrusted content (user text, OCR or vision text, stored user-authored values) as labelled data.

The wrapper is a tag the system prompt explains. Any copy of the closing tag inside the content is
neutralised so the content cannot break out of its block.
"""
from __future__ import annotations

import json
import re
from typing import Any

_TAG = re.compile(r"<\s*/?\s*untrusted_data[^>]*>", re.IGNORECASE)
_SOURCES = {"user_message", "meal_note", "image_text", "stored_memory", "stored_record", "document", "recipe_request",
            "recipe_avoid", "recipe_dislikes"}


def neutralise(text: str) -> str:
    return _TAG.sub(lambda m: m.group(0).replace("<", "&lt;").replace(">", "&gt;"), text)


def wrap_untrusted(text: str, *, source: str) -> str:
    if source not in _SOURCES:
        raise ValueError(f"unknown untrusted source {source}")
    return f'<untrusted_data source="{source}">\n{neutralise(text)}\n</untrusted_data>'


def wrap_json(value: Any, *, source: str) -> str:
    return wrap_untrusted(json.dumps(value, ensure_ascii=False, default=str), source=source)
