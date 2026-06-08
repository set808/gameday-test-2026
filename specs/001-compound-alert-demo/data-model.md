# Data Model: Compound Alert GameDay Demo

**Phase**: 1 (Design)
**Date**: 2026-06-08

The demo has **no persistent storage** and no relational schema. The "data model" here is
the set of typed objects that flow between components: from the target container's
telemetry, through the participant-authored alert design, into the evaluator's verdict.
Each object below names its source of truth and the validation rules that govern it.

---

## Telemetry-side objects

### `ContainerSample` event (provided by New Relic Infrastructure)

Source: New Relic platform (the infra agent emits it).

Fields used by this demo:

| Field | Type | Notes |
|---|---|---|
| `containerName` | string | Stable identifier for the target container, set by the target's image label. The participant's NRQL filters on this. |
| `cpuPercent` | number (0–100) | Per-container CPU usage. Drives the CPU saturation condition. |
| `memoryResidentSizeBytes` | number | Resident memory. Drives the memory saturation condition. |
| `timestamp` | number (ms epoch) | Standard NR event timestamp. |

The demo does not own this schema; it relies on the documented New Relic shape and only
filters/aggregates with NRQL.

---

## Participant-authored objects (as code)

These live in the participant's IaC (the reference uses Terraform). They are not provided
by scaffolding.

### Alert Condition (CPU)

Source: `solutions/reference/terraform/main.tf` → `newrelic_nrql_alert_condition.cpu`.

| Field | Value |
|---|---|
| Event source | `ContainerSample` |
| Filter | `containerName = var.target_container_name` |
| Aggregation | average `cpuPercent` over 1-minute window |
| Threshold | configurable; defaults to `> 80` for the duration of the window |
| Signal identifier (in payload) | `cpu_saturation` |

### Alert Condition (Memory)

Source: `solutions/reference/terraform/main.tf` → `newrelic_nrql_alert_condition.memory`.

| Field | Value |
|---|---|
| Event source | `ContainerSample` |
| Filter | `containerName = var.target_container_name` |
| Aggregation | average `memoryResidentSizeBytes` over 1-minute window |
| Threshold | configurable; defaults to `> 300_000_000` (≈ 286 MiB) for the duration of the window |
| Signal identifier (in payload) | `memory_saturation` |

### Policy / Incident Grouping

Source: `solutions/reference/terraform/main.tf` → `newrelic_alert_policy`.

| Field | Value |
|---|---|
| `incident_preference` | `PER_POLICY` (groups violations from both conditions into a single incident, which is the load-bearing GameDay design choice) |
| Conditions attached | the two alert conditions above |

A participant who picks `PER_CONDITION` will produce two separate incidents during outage
and will score FAILED-on-outage; this is the lesson.

### Workflow + Destination

Source: `solutions/reference/terraform/main.tf` → `newrelic_workflow` and
`newrelic_notification_destination`.

| Field | Value |
|---|---|
| Destination type | webhook |
| Destination URL | `${var.webhook_url}` (read from cloudflared at bring-up time) |
| Destination payload template | A JSON template producing a body conformant to `contracts/payload-schema.json` |
| Workflow filter | issues from the policy above |

The destination's payload template is the only place where the participant maps New Relic
incident state into the contract. Mismatch here causes the evaluator to reject the
payload (FR-009).

---

## Evaluator-side objects (provided by scaffolding)

### Webhook Payload

Source of truth: `contracts/payload-schema.json` (mirrored at the repo root for runtime
consumption).

Required shape (informal — see the schema for authoritative definition):

```json
{
  "scenario": "outage",
  "container_name": "compound-alert-target",
  "incident_id": "nr-incident-12345",
  "signals": ["cpu_saturation", "memory_saturation"],
  "opened_at": "2026-06-08T12:00:00Z"
}
```

Validation rules:
- `signals` is an array of strings drawn from the closed set
  `{"cpu_saturation", "memory_saturation"}`. Unknown identifiers are rejected.
- `signals` MUST contain at least one element. An empty array is rejected.
- `container_name` MUST equal the configured target name. (Soft check: logged but not
  hard-rejected, because facilitators may rename for AWS port testing.)
- `scenario` is OPTIONAL — most workflow templates won't know it. When present, it is
  echoed in the verdict for clarity.

### Verdict

Emitted to evaluator stdout and `./var/verdicts.log`. Not a wire format.

| Field | Type | Notes |
|---|---|---|
| `verdict` | enum | `PASSED` \| `FAILED` \| `REJECTED` \| `TIMEOUT` |
| `signals_seen` | array | Echoed from the payload's `signals` field. |
| `signals_missing` | array | The complement against the closed set. Empty for PASSED; non-empty for FAILED. |
| `scenario` | string \| null | Echoed if present in the payload. |
| `incident_id` | string | Echoed for cross-reference with the New Relic UI. |
| `rationale` | string | Human-readable one-liner. SC-008 requires the missing signal to appear here. |
| `at` | timestamp | Wall-clock time the verdict was emitted. |

### Compound rule

```text
verdict = PASSED  iff  set(payload.signals) == {"cpu_saturation", "memory_saturation"}
verdict = FAILED  iff  set(payload.signals) ⊊ {"cpu_saturation", "memory_saturation"}  (i.e. proper subset, non-empty)
verdict = REJECTED  iff  payload fails JSON Schema validation
verdict = TIMEOUT iff  no payload received within the documented window after a scenario starts
                       (timeout watcher is OPTIONAL for v1; see tasks.md)
```

---

## State transitions

The evaluator is stateless. Each incoming payload produces exactly one verdict. There is no
"session" or aggregation across payloads. A participant runs a scenario, an incident opens,
the workflow fires, the evaluator emits one verdict. Repeat.

The only externally observed state is the rolling verdict log file, used for facilitator
review.

---

## Out of scope for this iteration

- Per-account or per-participant tracking (no user model).
- Verdict aggregation, scoring across multiple runs, or a leaderboard.
- AWS-side variants of any object above (the schema is identical there; only
  scaffolding's provisioning surface changes).
