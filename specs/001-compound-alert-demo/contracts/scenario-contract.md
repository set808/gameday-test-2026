# Scenario Invocation Contract

**Phase**: 1 (Design)
**Date**: 2026-06-08

This is a small surface — two shell scripts — but a contract nonetheless: participants and
facilitators rely on these to behave consistently across hosts.

---

## `scenarios/noise.sh`

**Purpose**: Drive the target container's CPU above the alert threshold while leaving its
memory below threshold.

**Invocation**:

```bash
./scenarios/noise.sh
```

**Behavior**:
- Runs `docker compose exec target stress-ng --cpu 4 -t 120s` and exits when the load
  finishes.
- Prints a banner with the absolute load parameters before starting.
- Exits non-zero if the target service is not running.

**Bounds (Constitution Principle III)**:
- 4 CPU workers, fixed; the target is capped at `cpus: 1.5` so workers contend within the
  cap regardless of host capacity.
- 180-second duration, fixed (long enough for NR's 60s threshold_duration + sustained-overlap window + workflow processing).
- No memory load.

**Exit code semantics**:
- `0` — load completed normally.
- non-zero — failed to start the load (target not running, docker daemon down, etc.).
  Verdict pipeline is independent of exit code; the evaluator decides verdicts based on
  what New Relic delivers.

---

## `scenarios/outage.sh`

**Purpose**: Drive the target container's CPU **and** memory above their respective alert
thresholds at the same time, in the same incident.

**Invocation**:

```bash
./scenarios/outage.sh
```

**Behavior**:
- Runs `docker compose exec target stress-ng --cpu 4 --vm 1 --vm-bytes 384M -t 120s` and
  exits when the load finishes.
- Prints a banner with the absolute load parameters before starting.
- Exits non-zero if the target service is not running.

**Bounds (Constitution Principle III)**:
- 4 CPU workers, fixed.
- 1 VM worker holding 384 MB resident, fixed; target memory limit is `512M` so the load
  fits with headroom.
- 180-second duration, fixed (long enough for NR's 60s threshold_duration + sustained-overlap window + workflow processing).

---

## Stability guarantees

- Script names, locations, and exit-code semantics are stable for the lifetime of v1.
- The exact stress-ng parameters MAY change across patch versions if New Relic alert
  thresholds in the reference solution change in lockstep.
- Scripts MUST NOT add host-relative knobs (`%`, `$(nproc)`, `$(free -m)`, etc.) — this is
  a PR-time review check.

## Out of scope

- A "soak" or "ramp" scenario. v1 ships only noise and outage.
- Any scenario that triggers signals outside the closed set
  `{"cpu_saturation", "memory_saturation"}`.
