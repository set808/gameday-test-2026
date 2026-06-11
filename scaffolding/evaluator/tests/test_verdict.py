"""Compound rule tests."""

from __future__ import annotations

from evaluator.verdict import decide


def _payload(signals: list[str], scenario: str | None = None) -> dict:
    return {
        "scenario": scenario,
        "container_name": "compound-alert-target",
        "incident_id": "nr-test-1",
        "signals": signals,
        "opened_at": "2026-06-08T12:00:00Z",
    }


def test_passed_when_both_signals_present():
    v = decide(_payload(["cpu_saturation", "memory_saturation"], "outage"))
    assert v.verdict == "PASSED"
    assert v.signals_seen == ["cpu_saturation", "memory_saturation"]
    assert v.signals_missing == []


def test_failed_with_only_cpu_signal_names_missing_memory():
    v = decide(_payload(["cpu_saturation"], "noise"))
    assert v.verdict == "FAILED"
    assert v.signals_seen == ["cpu_saturation"]
    assert v.signals_missing == ["memory_saturation"]
    assert "memory not elevated" in v.rationale.lower()


def test_failed_with_only_memory_signal_names_missing_cpu():
    v = decide(_payload(["memory_saturation"]))
    assert v.verdict == "FAILED"
    assert v.signals_seen == ["memory_saturation"]
    assert v.signals_missing == ["cpu_saturation"]
    assert "cpu not elevated" in v.rationale.lower()


def test_signal_order_is_normalized():
    v_a = decide(_payload(["cpu_saturation", "memory_saturation"]))
    v_b = decide(_payload(["memory_saturation", "cpu_saturation"]))
    assert v_a.signals_seen == v_b.signals_seen


def test_scenario_is_echoed_when_present():
    v = decide(_payload(["cpu_saturation"], "noise"))
    assert v.scenario == "noise"


def test_scenario_is_none_when_absent():
    payload = _payload(["cpu_saturation", "memory_saturation"])
    payload.pop("scenario")
    v = decide(payload)
    assert v.scenario is None
    assert v.verdict == "PASSED"
