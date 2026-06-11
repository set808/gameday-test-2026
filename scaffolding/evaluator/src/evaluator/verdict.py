"""Compound rule: PASSED iff a single payload's `signals` list contains both
saturation signal identifiers; FAILED otherwise.

Pure function. Zero I/O. Tested in tests/test_verdict.py.
"""

from __future__ import annotations

from dataclasses import dataclass, asdict
from datetime import datetime, timezone

ALL_SIGNALS = frozenset({"cpu_saturation", "memory_saturation"})


@dataclass(frozen=True)
class Verdict:
    verdict: str  # "PASSED" | "FAILED"
    signals_seen: list[str]
    signals_missing: list[str]
    scenario: str | None
    incident_id: str
    rationale: str
    at: str  # ISO 8601 UTC

    def to_dict(self) -> dict:
        return asdict(self)


def decide(payload: dict) -> Verdict:
    seen = set(payload.get("signals", []))
    missing = sorted(ALL_SIGNALS - seen)
    seen_sorted = sorted(seen)

    if seen == ALL_SIGNALS:
        verdict = "PASSED"
        rationale = (
            "Both CPU and memory saturation observed in the same incident; "
            "this is a high-confidence, actionable correlation."
        )
    else:
        verdict = "FAILED"
        if "memory_saturation" in missing:
            rationale = (
                "Single-signal incident: memory not elevated. A naive alert "
                "would have paged on a false positive."
            )
        elif "cpu_saturation" in missing:
            rationale = (
                "Single-signal incident: CPU not elevated. A naive alert "
                "would have paged on a false positive."
            )
        else:
            rationale = "Single-signal incident."

    return Verdict(
        verdict=verdict,
        signals_seen=seen_sorted,
        signals_missing=missing,
        scenario=payload.get("scenario"),
        incident_id=payload["incident_id"],
        rationale=rationale,
        at=datetime.now(timezone.utc).isoformat(),
    )
