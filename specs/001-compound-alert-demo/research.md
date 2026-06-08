# Research: Compound Alert GameDay Demo

**Phase**: 0 (Outline & Research)
**Date**: 2026-06-08

The spec entered planning with no `[NEEDS CLARIFICATION]` markers. This document records
the technology choices made for the plan and the alternatives considered, so future readers
(and a future CloudFormation port) understand why each piece was picked.

---

## Decision 1: Webhook exposure mechanism

**Decision**: `cloudflared` ephemeral tunnel as a Compose service. The container starts with
`cloudflared tunnel --url http://evaluator:8080`, prints a fresh public URL on each
bring-up, and the bring-up script captures that URL into `./var/webhook_url.txt`.

**Rationale**:
- Free, no account, no token. Works on any laptop with no participant signup.
- Keeps the "wire your destination to a URL" lesson in scope (FR-017): the participant has
  to read the URL and pass it into their Terraform variables, which mirrors the real
  workflow-design exercise.
- Compose-native. Same tunnel binary works on macOS and Linux.

**Trade-off accepted**: URL changes on each bring-up. Participants re-apply Terraform with
an updated `webhook_url` variable when they restart. This is documented and is consistent
with how `terraform.tfvars` works.

**Alternatives considered**:
- **ngrok** — equivalent UX but free tier rotates URLs anyway and requires an authtoken
  (one more credential to manage). Rejected.
- **Polling NerdGraph** — eval pulls open incidents instead of receiving webhooks. Removes
  inbound networking entirely, but conflicts with FR-017 ("destination MUST send the
  payload to the evaluator's documented webhook URL") and removes destination wiring from
  the GameDay exercise. Rejected.
- **Pluggable, default cloudflared** — let participants override with their own tunnel via
  `WEBHOOK_PUBLIC_URL`. Defer; can be added later without spec changes if requested. Not
  rejected, just deferred.

---

## Decision 2: Evaluator language and stack

**Decision**: Python 3.12 + FastAPI + `jsonschema` + `uvicorn`. Packaged with `pyproject.toml`.

**Rationale**:
- `jsonschema` (Python) is the most direct way to validate a JSON Schema document; the
  schema lives in `contracts/payload-schema.json` and the evaluator loads it once at
  startup. Schema rejection (FR-009) becomes a one-call validation with clear error paths.
- FastAPI keeps the webhook endpoint, the schema rejection error response, and the verdict
  emission to ~50 lines of readable code.
- Python is broadly readable for a GameDay audience that may include participants who don't
  primarily write Python.

**Alternatives considered**:
- **Node + Ajv** — equivalent capability; rejected because Python's `jsonschema` produces
  more readable error messages out of the box, which matters for SC-008 (FAILED-on-outage
  must name the missing signal).
- **Go** — produces a static binary, no runtime install; rejected because schema-validation
  ergonomics are weaker and the demo gets harder to read.

---

## Decision 3: Reference solution's IaC tool

**Decision**: Terraform 1.6+ with the `newrelic/newrelic` provider (3.x).

**Rationale**:
- The `newrelic` provider exposes `newrelic_nrql_alert_condition`, `newrelic_alert_policy`,
  `newrelic_workflow`, and `newrelic_notification_destination` as first-class resources —
  the exact set the participant needs.
- Most widely recognized IaC tool among GameDay audiences.
- Documents itself: a participant reading `solutions/reference/terraform/main.tf` after the
  exercise sees a complete recipe they can adapt.

**Alternatives considered**:
- **Pulumi** — equivalent capability, smaller audience. Rejected for reference; participants
  who prefer Pulumi can still bring it (the contract is the schema, not the tool).
- **Shell + NerdGraph** — minimal-deps, but verbose and harder to keep idempotent. Rejected
  for the reference; left available as a contrarian option for participants.

---

## Decision 4: Container orchestration

**Decision**: Docker Compose (`docker-compose.yml` at repo root).

**Rationale**:
- "Single bring-up command" (FR-002) maps cleanly to `scripts/up.sh` → `docker compose up`.
- Compose's `deploy.resources.limits` directly satisfies Constitution Principle III with
  declarative `cpus: 1.5` / `memory: 512M` on the target service.
- macOS and Linux both have Docker Desktop / Docker Engine support.

**Alternatives considered**:
- **Podman Compose** — works for many participants but more friction on macOS. Documented
  as a participant-side substitute, not the default.
- **kind / minikube** — overkill for a single-host demo. Rejected.

---

## Decision 5: Load generation

**Decision**: `stress-ng` installed in the target image, invoked from
`scenarios/noise.sh` and `scenarios/outage.sh` via `docker compose exec target`.

**Knobs** (absolute, per Constitution Principle III):
- noise: `stress-ng --cpu 4 -t 120s` — 4 CPU workers for 120 seconds. Memory untouched.
- outage: `stress-ng --cpu 4 --vm 1 --vm-bytes 384M -t 120s` — 4 CPU workers plus one VM
  worker holding 384 MB resident, for 120 seconds.

**Container limits**: `cpus: 1.5`, `memory: 512M` (Compose). The 4 CPU workers cap
themselves at the cgroup CPU limit; the 384 MB VM worker fits under the 512 MB memory limit
with headroom for stress-ng overhead.

**Rationale**:
- All knobs are integers/bytes. No `%`, no `$(nproc)`, no host-relative expressions. The
  load behaves identically on a 4-core MacBook Air and a 16-core workstation.
- Container CPU/memory ceilings make "destabilize the host" impossible regardless of how a
  scenario script is misedited.

**Alternatives considered**:
- **Custom Python/Go load generator** — more code to maintain, no benefit. Rejected.
- **`stress` (the older, smaller binary)** — fine for CPU but its memory test (`--vm`) is
  less predictable. Rejected.

---

## Decision 6: Telemetry source

**Decision**: New Relic Infrastructure agent in a sidecar/companion container, configured
to ship `ContainerSample` events for the target container.

**Rationale**:
- `ContainerSample` is the documented event type carrying per-container CPU and memory
  metrics with a `containerName` attribute (Constitution Principle IV).
- The infra agent auto-discovers Docker containers on the host; no per-container
  instrumentation needed.

**Alternatives considered**:
- **OpenTelemetry collector with the Docker stats receiver** — viable but produces
  metrics, not events; participants would have to NRQL against `Metric`, which is a
  different (and less GameDay-like) lesson. Rejected.
- **Embedding the agent in the target image** — couples the target to NR. Rejected; the
  sidecar pattern keeps the target a pure stress-ng workload.

---

## Decision 7: Reference solution placement

**Decision**: `solutions/reference/` subtree on `main`, with a prominent `README.md` that
asks participants not to read it during the exercise.

**Rationale**:
- Easier to keep in sync with the schema and scaffolding than a separate branch.
- Participant solutions can land at `solutions/me/` (or any sibling), which makes the
  parallel structure obvious.
- Discoverable for facilitators doing pre-flight verification.

**Alternatives considered**:
- **Separate `solution` branch** — invisible by default but harder to keep in sync. Rejected.
- **Outside the repo entirely** — defeats Constitution Principle I (everything as code in
  the repo). Rejected.

---

## Decision 8: Verdict delivery

**Decision**: Stdout of the evaluator service (visible via `docker compose logs evaluator`)
plus a rolling `./var/verdicts.log` file. No web UI.

**Rationale**:
- Spec assumption already commits to "terminal/console output" for verdicts.
- A log file enables post-run inspection (e.g., facilitator review, scripted assertions).
- No UI keeps the dependency surface small.

**Alternatives considered**:
- **Web dashboard** — out of scope per spec assumptions. Rejected for this iteration.

---

## Open questions for `/speckit-tasks` and implementation

None blocking. The following are acknowledged but small enough to settle inside specific
tasks rather than requiring further research:

- Exact stress-ng install path (alpine `apk add` vs. a slim Debian base) — minor.
- Whether the reference Terraform uses `newrelic_workflow` + `newrelic_notification_channel`
  or the older `newrelic_alert_channel` — provider docs lookup at task time.
- Compose service ordering: evaluator must come up before cloudflared can advertise its
  URL; resolved with `depends_on` + a small startup wait — a task detail.
