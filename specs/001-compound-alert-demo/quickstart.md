# Quickstart: Compound Alert GameDay Demo

**Phase**: 1 (Design)
**Date**: 2026-06-08

This is the **validation guide** that proves the feature works end-to-end. It mirrors what
the eventual `README.md` will tell a participant, but is written here as the design-time
runbook so reviewers can walk it during plan / pre-implementation review.

Each section ends with a copy-pasteable verification command and the expected outcome
(Constitution Principle II).

---

## Prerequisites

- Docker Desktop 4.x or Docker Engine 24+ (`docker compose version` works).
- Terraform 1.6+ (only required to apply the reference solution; participants who pick a
  different IaC tool can skip this).
- A New Relic account with:
  - An ingest **license key** → exported as `NEW_RELIC_LICENSE_KEY`.
  - A **User API key** → exported as `NEW_RELIC_USER_API_KEY`.
  - Numeric **account ID** → exported as `NEW_RELIC_ACCOUNT_ID`.
- Internet connectivity (telemetry ingest + cloudflared tunnel).
- ~4 GB free RAM and 2 free CPU cores.

Set credentials via a local `.env` file (gitignored):

```bash
cp .env.example .env
# fill in the three values; placeholders are obvious
```

---

## Phase A — Bring up the scaffolding

**DoD**: target, agent, evaluator, and cloudflared services are all running, the
evaluator's public webhook URL is captured, and `ContainerSample` events for
`compound-alert-target` are visible in New Relic.

**Run**:

```bash
./scripts/up.sh
```

This script:
1. Validates the three required environment variables; fails loudly if any are missing
   (Constitution V).
2. Starts the Compose stack.
3. Waits for cloudflared to advertise a public URL, captures it to
   `./var/webhook_url.txt`, and prints it.

**Verify**:

```bash
./scripts/verify.sh phase-a
```

Expected output (substring match):

```text
[OK] services running: target, agent, evaluator, cloudflared
[OK] webhook URL captured: https://<random>.trycloudflare.com
[OK] ContainerSample for containerName=compound-alert-target visible in last 2 minutes
```

---

## Phase B — Apply the reference participant solution

**DoD**: two NRQL alert conditions, one alert policy with `PER_POLICY` grouping, one
workflow, and one webhook destination exist in the New Relic account, all pointing at the
captured webhook URL.

**Run** (only for facilitator pre-flight; participants will author their own equivalent):

```bash
cd solutions/reference/terraform
cp terraform.tfvars.example terraform.tfvars
# fill in: account_id, target_container_name, webhook_url (paste from var/webhook_url.txt)
terraform init
terraform apply -auto-approve
cd -
```

**Verify**:

```bash
./scripts/verify.sh phase-b
```

Expected output (substring match):

```text
[OK] alert conditions: cpu, memory (both query ContainerSample by containerName)
[OK] policy incident_preference: PER_POLICY
[OK] workflow destination URL matches captured webhook URL
```

---

## Phase C — Outage scenario produces PASSED (US1 acceptance)

**DoD**: running `outage.sh` causes a single incident to open carrying both saturation
signals, the workflow delivers one payload to the evaluator, and the evaluator emits a
PASSED verdict naming both signals.

**Run**:

```bash
./scenarios/outage.sh
```

Wait up to 90 seconds after the alert opens (visible in New Relic UI or `verify.sh
phase-c-incident-open`). Then:

**Verify**:

```bash
./scripts/verify.sh phase-c
```

Expected output (substring match):

```text
[OK] last verdict: PASSED
[OK] signals_seen: ["cpu_saturation", "memory_saturation"]
[OK] signals_missing: []
```

---

## Phase D — Noise scenario produces FAILED (US2 acceptance)

**DoD**: running `noise.sh` causes an incident to open carrying only the CPU signal, the
workflow delivers one payload, and the evaluator emits a FAILED verdict listing CPU only
with rationale "memory not elevated."

**Run**:

```bash
./scenarios/noise.sh
```

Wait up to 90 seconds after the alert opens. Then:

**Verify**:

```bash
./scripts/verify.sh phase-d
```

Expected output (substring match):

```text
[OK] last verdict: FAILED
[OK] signals_seen: ["cpu_saturation"]
[OK] signals_missing: ["memory_saturation"]
[OK] rationale contains: "memory not elevated"
```

---

## Phase E — Reproducibility / first-time participant flow (US3 acceptance)

**DoD**: a fresh clone, only the README, only the three credentials, and a participant's
own (non-reference) IaC reach both verdicts.

**Run** (manually, by a reviewer who has not contributed):

```bash
git clean -fdx        # only on a throwaway clone
./scripts/up.sh
# author your own alerting (Terraform / Pulumi / shell+NerdGraph / ...)
# apply it
./scenarios/noise.sh && sleep 90 && ./scripts/verify.sh phase-d
./scenarios/outage.sh && sleep 90 && ./scripts/verify.sh phase-c
```

Both verifications MUST pass without consulting `solutions/reference/`.

---

## Tear-down

```bash
./scripts/down.sh
cd solutions/reference/terraform && terraform destroy -auto-approve && cd -
```

`down.sh` stops Compose and removes the captured `var/webhook_url.txt`. Terraform destroy
removes the alert conditions, policy, workflow, and destination from the New Relic account.

---

## Notes

- The cloudflared URL changes on each `up.sh`. Re-apply Terraform with the new
  `webhook_url` if the reference (or your own solution) hard-coded the previous one.
- Verdicts are also persisted to `./var/verdicts.log` for post-run inspection.
- If the evaluator emits `REJECTED` rather than PASSED/FAILED, the workflow's payload
  template does not conform to `contracts/payload-schema.json`. The rejection error
  message names the violated field.
