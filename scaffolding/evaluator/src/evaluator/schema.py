"""Loads and validates payloads against contracts/payload-schema.json.

The schema file is the single source of truth shared with the participant's
workflow destination (Constitution Principle IV).
"""

from __future__ import annotations

import json
import os
from pathlib import Path

from jsonschema import Draft202012Validator

DEFAULT_SCHEMA_PATH = Path("/app/contracts/payload-schema.json")


class SchemaValidator:
    def __init__(self, schema_path: Path | None = None):
        path = schema_path or Path(
            os.getenv("EVALUATOR_SCHEMA_PATH", str(DEFAULT_SCHEMA_PATH))
        )
        self._path = path
        with path.open() as f:
            self._schema = json.load(f)
        self._validator = Draft202012Validator(self._schema)

    @property
    def path(self) -> Path:
        return self._path

    def errors(self, payload: dict) -> list[str]:
        """Return a list of human-readable validation errors. Empty list = valid."""
        msgs: list[str] = []
        for err in self._validator.iter_errors(payload):
            location = "/".join(str(p) for p in err.absolute_path) or "<root>"
            msgs.append(f"{location}: {err.message}")
        return msgs
