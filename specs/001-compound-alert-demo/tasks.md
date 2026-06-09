---

description: "Tasks for the Compound Alert GameDay Demo"
---

# Tasks: Compound Alert GameDay Demo

**Input**: Design documents from `/specs/001-compound-alert-demo/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md

**Tests**: Included for the evaluator service (the only meaningfully testable code surface).
The reference Terraform's "test" is `terraform validate` + `terraform plan`, run as part of
Phase B verification.

**Organization**: Tasks are grouped by user story so each story can be implemented and
verified independently. Phase verification commands map directly to the DoDs in
`specs/001-compound-alert-demo/quickstart.md`.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1, US2, US3)
- File paths are repository-relative

## Path Conventions

- Repo root contains: `docker-compose.yml`, `.env.example`, `.gitignore`, `README.md`
- Scaffolding (provided to participants): `scaffolding/`
- Runtime contract (loaded by the evaluator): `contracts/`
- Load scripts: `scenarios/`
- Reference + participant alert designs: `solutions/`
- Entry-point and verification scripts: `scripts/`

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Initialize repo skeleton and credential plumbing.

- [X] T001 Create top-level project tree per `plan.md` Project Structure (empty dirs: `scaffolding/{target,agent,evaluator,exposure}`, `contracts/`, `scenarios/`, `solutions/reference/terraform/`, `scripts/lib/`, `var/`)
- [X] T002 [P] Add `.gitignore` at repo root excluding `.env`, `var/`, `solutions/me/`, Terraform state files (`*.tfstate*`, `.terraform/`) (also added `.dockerignore` per `/speckit-implement` ignore-file checks)
- [X] T003 [P] Add `.env.example` at repo root with placeholders for `NEW_RELIC_LICENSE_KEY`, `NEW_RELIC_USER_API_KEY`, `NEW_RELIC_ACCOUNT_ID` (no real values; one comment line per variable explaining its scope)
- [X] T004 [P] Implement `scripts/lib/env.sh` to source `.env` and verify the three required variables are non-empty; print a clear error naming the missing variable (Constitution V) and exit non-zero if any is missing
- [X] T005 [P] Add `var/.gitkeep` so the runtime artifact dir exists in fresh clones (used for `webhook_url.txt` and `verdicts.log`)

**Checkpoint**: Repo skeleton exists; `bash scripts/lib/env.sh` exits 0 with a populated `.env` and exits non-zero with clear messages otherwise.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: All scaffolding pieces every user story shares — target container, telemetry,
exposure, the canonical schema, and the evaluator that grades payloads.

**⚠️ CRITICAL**: No user-story phase can begin until this phase is complete.

### Payload schema (the contract)

- [X] T006 [P] Copy `specs/001-compound-alert-demo/contracts/payload-schema.json` to `contracts/payload-schema.json` (runtime canonical location loaded by evaluator and referenced by reference Terraform)

### Target container + telemetry agent + tunnel

- [X] T007 [P] Author `scaffolding/target/Dockerfile` based on `alpine:3` with `apk add --no-cache stress-ng`, `LABEL com.newrelic.containerName=compound-alert-target`, default `CMD ["sleep", "infinity"]`
- [X] T008 [P] Author `scaffolding/agent/newrelic-infra.yml` configuring the New Relic Infrastructure agent to ship `ContainerSample` events; license key sourced from `NEW_RELIC_LICENSE_KEY` env (no hard-coded value)
- [X] T009 [P] Author `scaffolding/exposure/cloudflared.entrypoint.sh` that runs `cloudflared tunnel --url http://evaluator:8080`, parses the public URL from cloudflared's stderr, writes it to `/shared/webhook_url.txt` (a volume shared with `scripts/up.sh`), and tails the tunnel

### Evaluator (Python service)

- [X] T010 [P] Author `scaffolding/evaluator/pyproject.toml` declaring `fastapi`, `uvicorn[standard]`, `jsonschema`, and dev deps `pytest`, `httpx`; package `evaluator`, src layout under `src/`
- [X] T011 [P] Create `scaffolding/evaluator/src/evaluator/__init__.py` (empty package marker)
- [X] T012 [P] Implement `scaffolding/evaluator/src/evaluator/schema.py`: `load_schema()` reads `contracts/payload-schema.json` once at startup; `validate(payload) -> list[str]` returns the list of validation errors (empty list = valid)
- [X] T013 [P] Implement `scaffolding/evaluator/src/evaluator/verdict.py`: pure function `decide(payload: dict) -> Verdict` applying the compound rule (PASSED iff `set(signals) == {"cpu_saturation", "memory_saturation"}`, else FAILED with `signals_missing` populated); returns a typed `Verdict` dataclass per `data-model.md` § Verdict
- [X] T014 Implement `scaffolding/evaluator/src/evaluator/app.py`: FastAPI app exposing `POST /webhook` that (a) validates body against schema, (b) returns 400 with rejection reason if invalid, (c) calls `decide()`, (d) appends a JSON line to `var/verdicts.log` and prints to stdout. Also expose `GET /healthz` returning `{"status":"ok"}`. Depends on T012, T013
- [X] T015 Author `scaffolding/evaluator/Dockerfile`: `python:3.12-slim`, copy `pyproject.toml` + `src/`, install with pip, expose port 8080, CMD `uvicorn evaluator.app:app --host 0.0.0.0 --port 8080`. Depends on T010, T014

### Evaluator tests

- [X] T016 [P] Implement `scaffolding/evaluator/tests/test_verdict.py` covering: PASSED on `["cpu_saturation","memory_saturation"]`; FAILED on `["cpu_saturation"]` with `signals_missing == ["memory_saturation"]`; FAILED on `["memory_saturation"]` with `signals_missing == ["cpu_saturation"]`; rationale string includes the missing-signal name (SC-008)
- [X] T017 [P] Implement `scaffolding/evaluator/tests/test_schema_validation.py` covering: rejects unknown signal name; rejects empty `signals` array; rejects missing `incident_id`; rejects extra top-level fields (`additionalProperties: false`); accepts a fully valid outage and noise payload
- [X] T018 [P] Implement `scaffolding/evaluator/tests/test_app.py` using `httpx.AsyncClient` and FastAPI's lifespan: POST a valid outage payload → 200 + verdict in stdout; POST an invalid payload → 400 with rejection reason naming the violated field; GET `/healthz` → 200

### Compose stack + entry-point scripts

- [X] T019 Author `docker-compose.yml` at repo root wiring four services: `target` (built from `scaffolding/target/Dockerfile`, `cpus: 1.5` / `memory: 512M` under `deploy.resources.limits`, `container_name: compound-alert-target`); `agent` (NR Infrastructure image, mounts docker socket, env `NEW_RELIC_LICENSE_KEY`, `depends_on: target`); `evaluator` (built from `scaffolding/evaluator/Dockerfile`, mounts `./contracts:/app/contracts:ro` and `./var:/app/var`); `cloudflared` (image `cloudflare/cloudflared`, runs `scaffolding/exposure/cloudflared.entrypoint.sh`, shares `./var` as `/shared`, `depends_on: evaluator`). Depends on T007, T008, T009, T015
- [X] T020 Implement `scripts/up.sh`: source `scripts/lib/env.sh`, run `docker compose up -d --build`, poll for `/healthz` to return 200, wait for `var/webhook_url.txt` to exist (timeout 60s), print the URL with a clear banner. Depends on T019
- [X] T021 [P] Implement `scripts/down.sh`: `docker compose down -v`; remove `var/webhook_url.txt`; print summary

### Verify-script framework + Phase A verification

- [X] T022 Implement `scripts/verify.sh` skeleton: dispatches on `$1` to phase functions (phase-a, phase-b, phase-c, phase-d, phase-e); each function exits 0 on success; unknown phase prints usage and exits 2
- [X] T023 Implement `scripts/verify.sh phase-a` checks: all four services in `docker compose ps` are running; `var/webhook_url.txt` exists and starts with `https://`; an NRQL query via `curl + NerdGraph + NEW_RELIC_USER_API_KEY` returns ≥1 `ContainerSample` row for `containerName='compound-alert-target'` in the last 2 minutes. Depends on T022, T020

**Checkpoint**: `./scripts/up.sh && ./scripts/verify.sh phase-a` passes on a clean machine. Quickstart Phase A's DoD is met. User-story phases can now begin.

---

## Phase 3: User Story 1 - Outage scenario produces PASSED (Priority: P1) 🎯 MVP

**Goal**: A facilitator (or any user) can apply the in-repo reference alerting design, run
`scenarios/outage.sh`, and observe the evaluator emit a PASSED verdict naming both signals.

**Independent Test**: After Phase A passes, follow Quickstart Phase B (apply reference
Terraform) then Phase C (run outage). `scripts/verify.sh phase-c` must pass.

### Reference participant solution (Terraform)

- [X] T024 [P] [US1] Author `solutions/reference/terraform/variables.tf` declaring: `account_id` (number), `user_api_key` (string, sensitive), `target_container_name` (string, default `"compound-alert-target"`), `webhook_url` (string), `cpu_threshold_percent` (number, default 80), `memory_threshold_bytes` (number, default 300000000)
- [X] T025 [US1] Author `solutions/reference/terraform/main.tf`: `terraform { required_providers { newrelic = ... } }`; `provider "newrelic"` configured from variables; `newrelic_alert_policy.compound` with `incident_preference = "PER_POLICY"`; `newrelic_nrql_alert_condition.cpu` querying `FROM ContainerSample SELECT average(cpuPercent) WHERE containerName = '${var.target_container_name}'` with the CPU threshold; `newrelic_nrql_alert_condition.memory` querying `FROM ContainerSample SELECT average(memoryResidentSizeBytes) WHERE containerName = '${var.target_container_name}'` with the memory threshold; `newrelic_notification_destination` of type `WEBHOOK` pointing at `${var.webhook_url}/webhook`; `newrelic_notification_channel` with a JSON template that emits a body conformant to `contracts/payload-schema.json` (using NR template variables for `incident_id`, `opened_at`, and a computed `signals` array based on which conditions are violating); `newrelic_workflow` filtering on the policy and routing to the destination. Depends on T024, T006
- [X] T026 [P] [US1] Author `solutions/reference/terraform/outputs.tf` exposing `policy_id`, `workflow_id`, `destination_id` for verification
- [X] T027 [P] [US1] Author `solutions/reference/terraform/terraform.tfvars.example` with placeholder lines for each input variable
- [X] T028 [P] [US1] Author `solutions/reference/README.md` with a prominent "DO NOT PEEK during the GameDay" note at the top, plus apply/destroy instructions and a link to the contract section in the root README

### Outage scenario

- [X] T029 [P] [US1] Implement `scenarios/outage.sh`: print banner with absolute parameters; run `docker compose exec target stress-ng --cpu 4 --vm 1 --vm-bytes 384M -t 120s`; exit non-zero if target service is not running. Constitution III: no host-relative knobs

### Phase B + Phase C verification

- [X] T030 [US1] Implement `scripts/verify.sh phase-b` checks (with reference Terraform applied): NerdGraph query confirms two NRQL conditions exist with `event = ContainerSample` and a `containerName` filter; alert policy has `incident_preference = PER_POLICY`; notification destination URL matches contents of `var/webhook_url.txt`. Depends on T022, T025
- [X] T031 [US1] Implement `scripts/verify.sh phase-c` checks: tail `var/verdicts.log`, parse the last JSON line; assert `verdict == "PASSED"`, `set(signals_seen) == {"cpu_saturation","memory_saturation"}`, `signals_missing == []`. Depends on T022, T014

**Checkpoint**: Outage scenario reproducibly produces PASSED. SC-003 satisfied for the reference design. The pipeline is end-to-end demonstrable.

---

## Phase 4: User Story 2 - Noise scenario produces FAILED (Priority: P2)

**Goal**: With the reference solution still applied, running `scenarios/noise.sh` causes
an incident carrying only the CPU signal; the evaluator emits a FAILED verdict naming the
missing memory signal.

**Independent Test**: After US1 passes, run `scenarios/noise.sh`, then
`scripts/verify.sh phase-d` must pass. No Terraform changes are needed: the
`PER_POLICY` policy from US1 produces a single-signal incident automatically when only
CPU saturates.

### Noise scenario

- [X] T032 [P] [US2] Implement `scenarios/noise.sh`: print banner with absolute parameters; run `docker compose exec target stress-ng --cpu 4 -t 120s`; exit non-zero if target service is not running. Constitution III: no host-relative knobs

### Phase D verification

- [X] T033 [US2] Implement `scripts/verify.sh phase-d` checks: tail `var/verdicts.log`, parse the last JSON line; assert `verdict == "FAILED"`, `signals_seen == ["cpu_saturation"]`, `signals_missing == ["memory_saturation"]`, and `rationale` substring contains "memory not elevated". Depends on T022, T014

**Checkpoint**: Both halves of the demo's argument are demonstrable from the reference design. The compound contrast (US1 PASSED vs US2 FAILED) is provable on demand.

---

## Phase 5: User Story 3 - First-time participant flow (Priority: P3)

**Goal**: A participant who has never seen the repository follows only the README,
authors their own alerting in any IaC tool, and reaches both verdicts without
peeking at the reference solution.

**Independent Test**: A reviewer follows `scripts/verify.sh phase-e` end-to-end against
their own (non-reference) alert design and both verdicts are emitted within the documented
time budget.

### Participant-facing documentation

- [X] T034 [US3] Author `README.md` at repo root with sections: (1) one-paragraph overview of the GameDay's lesson; (2) prerequisites (Docker, IaC tool, three credentials); (3) bring-up command (`./scripts/up.sh`) with expected output; (4) **The Contract** section listing the stable surface participants must hit (containerName, NRQL event/field names, signal identifiers from `contracts/payload-schema.json`, the webhook URL convention with `/webhook` path, the link to the JSON Schema file); (5) running scenarios; (6) interpreting verdicts (PASSED / FAILED / REJECTED / TIMEOUT); (7) tear-down. The README MUST NOT instruct any console-driven step (Constitution I)
- [X] T035 [P] [US3] Author `solutions/me/README.md` as a template for participants: explains where to drop their IaC, points back at the root README's Contract section, reminds them not to read `solutions/reference/`

### Phase E verification (full reproducibility runbook)

- [X] T036 [US3] Implement `scripts/verify.sh phase-e` as an orchestrator: assert no untracked changes in `solutions/reference/` (proxy for "participant did not peek"); run `phase-a`, then prompt the participant to apply their own design, then run `phase-d` (noise), then `phase-c` (outage); pass iff both verdicts match expectations. Document the manual gate in the script's banner. Depends on T031, T033

**Checkpoint**: All three user stories pass; SC-001 is verifiable; the demo is portable to a new participant's laptop.

---

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Hygiene that supports the constitution's review rules and SC-006
(AWS-portability boundary).

- [X] T037 [P] Author `CONTRIBUTING.md` at repo root listing the PR-time review checks derived from the constitution: no host-relative load expressions; no console-driven config; no hard-coded credentials; schema changes require evaluator + reference Terraform updates in the same commit; new phases require a verify.sh subcommand
- [X] T038 [P] Add a simple `scripts/lint.sh` that greps the repo for common Constitution-III/V violations (`%` next to load knobs, `$(nproc)`, `$(free`, hard-coded `NRAA-`/`NRAK-` key prefixes outside `.env.example`) and exits non-zero on any hit; this is the lightweight automated gate the constitution mentions. Scans only git-tracked files (so local-only `.env` / `terraform.tfvars` don't trip it) and skips descriptive docs.
- [X] T039 [P] Add a top-of-file comment block to `docker-compose.yml`, `scaffolding/target/Dockerfile`, and `solutions/reference/terraform/main.tf` naming the constitution principle each file most directly enforces, so reviewers know which gate applies on edits
- [X] T040 [P] Document the AWS-portability boundary in `solutions/reference/terraform/README.md`: list which files would be replaced under a future CloudFormation port (`docker-compose.yml`, `scaffolding/target/Dockerfile`, `scaffolding/exposure/`) and which files MUST remain untouched (`contracts/payload-schema.json`, `scaffolding/evaluator/`, `scenarios/`, `solutions/reference/terraform/main.tf`'s alert/policy/workflow logic). Verifies SC-006
- [X] T041 Run end-to-end smoke: `./scripts/down.sh && ./scripts/up.sh && ./scripts/verify.sh phase-a && (cd solutions/reference/terraform && terraform apply -auto-approve) && ./scripts/verify.sh phase-b && ./scenarios/outage.sh && sleep 90 && ./scripts/verify.sh phase-c && ./scenarios/noise.sh && sleep 90 && ./scripts/verify.sh phase-d`. Documented in `specs/001-compound-alert-demo/quickstart.md`. Verified manually 2026-06-09: phase-a/b/c/d all pass with the reference solution.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies; start immediately.
- **Foundational (Phase 2)**: Depends on Setup. **Blocks all user stories.**
- **US1 (Phase 3)**: Depends on Foundational. Self-contained otherwise.
- **US2 (Phase 4)**: Depends on Foundational. Reuses US1's reference Terraform (no new alert infra needed); can run after Foundational + T024–T028 alone if you want to test US2 first, but in priority order US1 is delivered first as MVP.
- **US3 (Phase 5)**: Depends on US1 and US2 being functionally complete (the README in T034 documents both verdicts).
- **Polish (Phase 6)**: After all user stories.

### Within each story

- Within US1: T024 → T025 (variables before main); T026, T027, T028, T029 are [P] with each other and with T025; T030, T031 come last (they verify the previous tasks).
- Within US2: T032 [P] with all of US1; T033 last.
- Within US3: T034 → T035 [P] with T034 → T036 last.

### Parallel opportunities

- **Setup**: T002, T003, T004, T005 all [P] after T001.
- **Foundational**: T006, T007, T008, T009, T010, T011, T012, T013 all [P]. Then T014 (depends on T012/T013), T015 (depends on T010/T014), T019 (depends on T007/T008/T009/T015). Tests T016, T017, T018 [P] with each other and with implementation.
- **US1**: T024 → {T025, T026 [P], T027 [P], T028 [P], T029 [P]} → {T030 [P], T031 [P]}.
- **US2**: T032 [P] alongside any US1 task; T033 last.
- **US3**: T034 → T035 [P] → T036.
- **Polish**: T037, T038, T039, T040 all [P]; T041 last.

---

## Implementation Strategy

### MVP First (User Story 1 only)

1. Complete Phase 1 (Setup).
2. Complete Phase 2 (Foundational) — this is the bulk of the scaffolding.
3. Complete Phase 3 (US1) — outage produces PASSED.
4. **STOP and VALIDATE**: run Quickstart Phase A → Phase B → Phase C; confirm PASSED.
5. Demo-able as the positive half of the lesson.

### Incremental Delivery

1. Setup + Foundational → scaffolding ready.
2. + US1 → outage demonstrates compound alerting (MVP).
3. + US2 → noise demonstrates the false-positive guard (the contrast).
4. + US3 → portable to first-time participants (README + reproducibility runbook).
5. + Polish → review hygiene and AWS-portability boundary documented.

### Suggested MVP scope

Phases 1 + 2 + 3 (T001–T031). Yields a runnable demo whose positive case (outage → PASSED)
is reproducible. Phase 4 (T032–T033) adds the negative case and is small; ship together
with US1 unless time-pressed.

---

## Notes

- [P] tasks edit different files and depend only on already-completed tasks.
- Setup, Foundational, and Polish phases have no `[Story]` label; user-story phases require it.
- Each phase ends with a verification command (Constitution Principle II); the next phase MUST NOT begin until that command passes on a clean run.
- Schema changes (`contracts/payload-schema.json`) require updates to the evaluator (T012/T014) AND the reference Terraform's payload template (T025) in the SAME commit (Constitution Principle IV).
- Avoid: host-relative load knobs, hard-coded credentials, console-driven setup, merging `NEW_RELIC_LICENSE_KEY` and `NEW_RELIC_USER_API_KEY` into one variable.
