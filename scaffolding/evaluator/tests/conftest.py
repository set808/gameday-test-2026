"""Shared pytest fixtures: point the evaluator at the repo's checked-in schema."""

from __future__ import annotations

import os
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
SCHEMA_PATH = REPO_ROOT / "contracts" / "payload-schema.json"


@pytest.fixture(autouse=True, scope="session")
def _set_schema_env(tmp_path_factory: pytest.TempPathFactory):
    log_path = tmp_path_factory.mktemp("evaluator-logs") / "verdicts.log"
    os.environ["EVALUATOR_SCHEMA_PATH"] = str(SCHEMA_PATH)
    os.environ["EVALUATOR_VERDICT_LOG"] = str(log_path)
    yield
