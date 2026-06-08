"""Schema rejection tests."""

from __future__ import annotations

from evaluator.schema import SchemaValidator


def _valid() -> dict:
    return {
        "scenario": "outage",
        "container_name": "compound-alert-target",
        "incident_id": "nr-1",
        "signals": ["cpu_saturation", "memory_saturation"],
        "opened_at": "2026-06-08T12:00:00Z",
    }


def test_valid_outage_payload_passes():
    v = SchemaValidator()
    assert v.errors(_valid()) == []


def test_valid_noise_payload_passes():
    v = SchemaValidator()
    p = _valid()
    p["scenario"] = "noise"
    p["signals"] = ["cpu_saturation"]
    assert v.errors(p) == []


def test_unknown_signal_rejected():
    v = SchemaValidator()
    p = _valid()
    p["signals"] = ["disk_saturation"]
    errs = v.errors(p)
    assert errs and any("disk_saturation" in e or "enum" in e.lower() for e in errs)


def test_empty_signals_rejected():
    v = SchemaValidator()
    p = _valid()
    p["signals"] = []
    errs = v.errors(p)
    assert errs and any("signals" in e.lower() for e in errs)


def test_missing_incident_id_rejected():
    v = SchemaValidator()
    p = _valid()
    p.pop("incident_id")
    errs = v.errors(p)
    assert errs and any("incident_id" in e for e in errs)


def test_extra_top_level_field_rejected():
    v = SchemaValidator()
    p = _valid()
    p["bonus_field"] = "nope"
    errs = v.errors(p)
    assert errs and any("bonus_field" in e or "additional" in e.lower() for e in errs)


def test_scenario_can_be_omitted():
    v = SchemaValidator()
    p = _valid()
    p.pop("scenario")
    assert v.errors(p) == []
