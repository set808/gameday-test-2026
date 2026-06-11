"""End-to-end webhook handler tests."""

from __future__ import annotations

import json

import pytest
from fastapi.testclient import TestClient


@pytest.fixture
def client():
    from evaluator.app import app

    return TestClient(app)


def test_healthz(client: TestClient):
    r = client.get("/healthz")
    assert r.status_code == 200
    assert r.json()["status"] == "ok"


def test_outage_payload_returns_passed(client: TestClient):
    r = client.post(
        "/webhook",
        json={
            "scenario": "outage",
            "container_name": "compound-alert-target",
            "incident_id": "nr-app-1",
            "signals": ["cpu_saturation", "memory_saturation"],
            "opened_at": "2026-06-08T12:00:00Z",
        },
    )
    assert r.status_code == 200
    body = r.json()
    assert body["verdict"] == "PASSED"
    assert sorted(body["signals_seen"]) == ["cpu_saturation", "memory_saturation"]


def test_noise_payload_returns_failed_with_rationale(client: TestClient):
    r = client.post(
        "/webhook",
        json={
            "scenario": "noise",
            "container_name": "compound-alert-target",
            "incident_id": "nr-app-2",
            "signals": ["cpu_saturation"],
            "opened_at": "2026-06-08T12:00:00Z",
        },
    )
    assert r.status_code == 200
    body = r.json()
    assert body["verdict"] == "FAILED"
    assert body["signals_missing"] == ["memory_saturation"]
    assert "memory not elevated" in body["rationale"].lower()


def test_invalid_payload_rejected_with_400(client: TestClient):
    r = client.post(
        "/webhook",
        json={"signals": ["disk_saturation"]},  # missing required fields, bad enum
    )
    assert r.status_code == 400
    detail = r.json()["detail"]
    assert detail["verdict"] == "REJECTED"
    assert detail["errors"]


def test_invalid_json_body_rejected(client: TestClient):
    r = client.post("/webhook", content=b"{not json", headers={"Content-Type": "application/json"})
    assert r.status_code == 400


def test_verdict_appended_to_log(client: TestClient, tmp_path):
    import os

    log_path = tmp_path / "verdicts.log"
    os.environ["EVALUATOR_VERDICT_LOG"] = str(log_path)
    # The app reads EVALUATOR_VERDICT_LOG at module import time, so we have to
    # also patch the imported constant.
    import evaluator.app as app_mod

    app_mod.VERDICT_LOG_PATH = log_path

    client.post(
        "/webhook",
        json={
            "container_name": "compound-alert-target",
            "incident_id": "nr-app-3",
            "signals": ["cpu_saturation", "memory_saturation"],
            "opened_at": "2026-06-08T12:00:00Z",
        },
    )

    assert log_path.exists()
    lines = [json.loads(l) for l in log_path.read_text().splitlines() if l]
    assert lines[-1]["verdict"] == "PASSED"
    assert lines[-1]["incident_id"] == "nr-app-3"
