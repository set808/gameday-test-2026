# Implementation Plan: Compound Alert GameDay Demo

**Branch**: `001-compound-alert-demo` | **Date**: 2026-06-08 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/001-compound-alert-demo/spec.md`

## Summary

Self-contained local demonstration. The repository ships **scaffolding** as a Docker Compose
stack: a target container under bounded CPU/memory limits running stress-ng, a New Relic
Infrastructure agent companion shipping `ContainerSample` telemetry, a stateless Python
evaluator that grades incoming webhook payloads against an in-repo JSON Schema, and a
`cloudflared` ephemeral tunnel that exposes the evaluator to the public internet for a New
Relic workflow destination. Two scenario scripts (`noise.sh`, `outage.sh`) drive the target
with absolute stress-ng knobs.

The **GameDay exercise** is for participants to author their own alerting design as code
(default reference uses Terraform with the `newrelic` provider): two NRQL conditions on
`ContainerSample` filtered by `containerName`, plus an incident-grouping policy and workflow
+ destination so a real outage produces a single payload listing both signals while noise
produces a single-signal payload. The compound rule lives in their alert design; the
evaluator just inspects the payload's signal list and emits **PASSED** iff both signal
identifiers are present.

A reference Terraform solution lives under `solutions/reference/` so the facilitator can
pre-flight the grader. Future AWS deployment (CloudFormation) is out of scope for this
iteration but the scaffolding's provisioning surface (Compose vs. CFN/ECS task defs) is the
only piece that would change.

## Technical Context

**Language/Version**:
- Evaluator: Python 3.12
- Reference participant solution: HCL (Terraform 1.6+)
- Bring-up & scenarios: POSIX shell

**Primary Dependencies**:
- `fastapi`, `uvicorn`, `jsonschema` (evaluator)
- `newrelic/newrelic` Terraform provider 3.x (reference solution)
- `stress-ng` inside the target container (load)
- New Relic Infrastructure agent (telemetry source for `ContainerSample`)
- `cloudflared` (ephemeral public URL for the evaluator)

**Storage**: None. Evaluator is stateless. Each verdict is appended to `./var/verdicts.log`
(local file, gitignored) and printed to the evaluator service's stdout (visible via
`docker compose logs evaluator`).

**Testing**:
- Evaluator: `pytest` + `httpx` for unit + contract tests (compound rule, schema rejection,
  webhook handler).
- Reference solution: `terraform validate` + `terraform plan` against a known account.
- End-to-end: phase verification commands in `scripts/verify.sh`, called from the
  per-phase Definitions of Done (Constitution Principle II).

**Target Platform**: Local Docker Compose on macOS or Linux laptops. Future AWS port via
CloudFormation is anticipated but explicitly out of scope here.

**Project Type**: Single project, multi-tree layout. Sub-trees correspond to conceptual
roles (scaffolding / contracts / scenarios / solutions / scripts).

**Performance Goals**:
- Bring-up to ready state in under 60 seconds on a 4-core laptop.
- Verdict emitted within 90 seconds of incident open (SC-007).
- Alert propagation 30–60 seconds (accepted, see spec Assumptions).

**Constraints**:
- Target container hard-capped at `--cpus 1.5 --memory 512m` (Docker Compose
  `deploy.resources.limits`). Absolute, not host-relative.
- Scenario load expressed only in absolute units: `stress-ng --cpu 4 -t 120s`,
  `stress-ng --cpu 4 --vm 1 --vm-bytes 384M -t 120s`.
- No console-driven configuration anywhere — all NR provisioning lives in
  `solutions/reference/terraform/` (or in the participant's own IaC).
- The two New Relic credentials remain distinct names: `NEW_RELIC_LICENSE_KEY` (ingest)
  and `NEW_RELIC_USER_API_KEY` (admin / Terraform).

**Scale/Scope**: One target container, one evaluator, one tunnel, two scenarios, two alert
conditions, one workflow, one destination. Single participant per laptop.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | How this plan satisfies it |
|---|---|
| **I. Everything as Code** | All NR objects (alert conditions, policy, workflow, destination) come from `solutions/reference/terraform/` (or the participant's IaC). All scaffolding state comes from `docker-compose.yml` plus configs under `scaffolding/`. README has zero "click in console" steps. |
| **II. Verifiable Phases** | `scripts/verify.sh` exposes one verify command per implementation phase; each phase's DoD in tasks.md will reference its specific command. `quickstart.md` reproduces the participant-facing verifications. |
| **III. Bounded, Safe Load** | Target is hard-capped at `cpus: 1.5` / `memory: 512M` in Compose. Scenario scripts use only absolute knobs (`--cpu 4`, `--vm-bytes 384M`, `-t 120s`). No host-relative percentages anywhere; this is a CI-style review check at PR time. |
| **IV. Consistent Telemetry Contract** | Both NRQL conditions in the reference solution query `FROM ContainerSample` with `WHERE containerName = var.target_container_name`. The webhook payload schema lives at `contracts/payload-schema.json` (copied at impl time from the spec's contracts dir). The evaluator loads that exact file at startup; schema changes require updates to evaluator + reference Terraform in the same commit. |
| **V. Credential Hygiene** | `.env.example` ships with placeholders for `NEW_RELIC_LICENSE_KEY`, `NEW_RELIC_USER_API_KEY`, `NEW_RELIC_ACCOUNT_ID`. `.env` is gitignored. The two NR keys never share an alias. The license key is consumed only by the infra agent; the User API key is consumed only by Terraform. Neither appears in source, image layers, or evaluator logs. |

**Result**: All gates pass at design time. No deviations to justify.

## Project Structure

### Documentation (this feature)

```text
specs/001-compound-alert-demo/
├── plan.md              # This file (/speckit-plan output)
├── research.md          # Phase 0 output
├── data-model.md        # Phase 1 output
├── quickstart.md        # Phase 1 output
├── contracts/           # Phase 1 output (payload schema, scenario contract)
│   ├── payload-schema.json
│   └── scenario-contract.md
├── checklists/
│   └── requirements.md  # Created during /speckit-specify
└── tasks.md             # Phase 2 output (/speckit-tasks)
```

### Source Code (repository root)

```text
.
├── docker-compose.yml             # scaffolding stack (target + agent + evaluator + cloudflared)
├── .env.example                   # placeholder values only
├── .gitignore                     # excludes .env, var/, solutions/me/
├── README.md                      # participant guide; carries the contract section
├── scaffolding/
│   ├── target/
│   │   └── Dockerfile             # alpine + stress-ng; LABEL com.newrelic.containerName
│   ├── agent/
│   │   └── newrelic-infra.yml     # NR Infrastructure agent config
│   ├── evaluator/
│   │   ├── pyproject.toml
│   │   ├── src/evaluator/
│   │   │   ├── __init__.py
│   │   │   ├── app.py             # FastAPI app; POST /webhook
│   │   │   ├── schema.py          # loads contracts/payload-schema.json
│   │   │   └── verdict.py         # compound rule
│   │   └── tests/
│   │       ├── test_verdict.py
│   │       ├── test_schema_validation.py
│   │       └── test_app.py
│   └── exposure/
│       └── cloudflared.entrypoint.sh   # extracts the public URL and prints it
├── contracts/
│   └── payload-schema.json        # runtime copy of the schema; same bytes as specs/.../contracts/
├── scenarios/
│   ├── noise.sh                   # docker compose exec target stress-ng --cpu 4 -t 120s
│   └── outage.sh                  # docker compose exec target stress-ng --cpu 4 --vm 1 --vm-bytes 384M -t 120s
├── solutions/
│   └── reference/
│       ├── README.md              # "DO NOT PEEK during the GameDay"
│       └── terraform/
│           ├── main.tf            # 2x newrelic_nrql_alert_condition, 1x policy, 1x workflow, 1x destination
│           ├── variables.tf
│           ├── outputs.tf
│           └── terraform.tfvars.example
└── scripts/
    ├── up.sh                      # the single bring-up command (FR-002)
    ├── down.sh
    ├── verify.sh                  # per-phase verification commands
    └── lib/
        └── env.sh                 # validates required env vars; fails loudly on missing
```

**Structure Decision**: Single project, multi-tree layout. Top-level directories map to
conceptual roles: `scaffolding/` is what the repo provides; `contracts/` is the bridge that
participant designs must hit; `scenarios/` is the load surface; `solutions/` is where the
reference (and participant) alerting designs live; `scripts/` are the entry points the
README points at. This layout makes Constitution Principle I (Everything as Code) visually
obvious and supports Principle IV (Consistent Telemetry Contract) by giving the schema a
single canonical home.

## Complexity Tracking

> No deviations from the constitution. Section intentionally empty.
