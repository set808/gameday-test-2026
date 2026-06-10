# Compound Alert GameDay Demo

A self-contained local exercise that proves **compound alerting beats single-signal
alerting** for resource saturation. You build the alerting yourself, as code; an
evaluator service grades your design.

The demo intentionally ships only the scaffolding (a target container under bounded
load, a New Relic ingest path, a verdict service, and a public webhook URL). The
participant's job — and the lesson — is to design the New Relic alert conditions,
incident grouping, workflow, and destination so that:

- The **outage** scenario (CPU + memory both saturating) produces a **PASSED**
  verdict — exactly one incident carrying both signals.
- The **noise** scenario (CPU only) produces a **FAILED** verdict — a single-signal
  incident a naive alert would have paged on.

A reference solution lives under `solutions/reference/terraform/` so a facilitator can
pre-flight the grader. Don't peek at it during the exercise.

---

## Prerequisites

- A Docker-compatible container runtime: Docker Desktop, Rancher Desktop, or Colima.
  Compose v2 (`docker compose`) is required.
- An IaC tool of your choice for the alerting (Terraform 1.6+ recommended; Pulumi,
  shell + NerdGraph, or anything else that talks to the New Relic API also works).
- A New Relic account with **two distinct credentials**:
  - **Ingest license key** → `NEW_RELIC_LICENSE_KEY`
  - **User API key** (admin scope) → `NEW_RELIC_USER_API_KEY`
- Numeric **account ID** → `NEW_RELIC_ACCOUNT_ID`
- macOS or Linux. ~4 GB free RAM, ~2 free CPU cores. Outbound internet to
  `*.newrelic.com` and `*.trycloudflare.com`.

```bash
cp .env.example .env
$EDITOR .env   # fill in real values; .env is gitignored
```

---

## Bring up the scaffolding

```bash
./scripts/up.sh
```

What this does:

1. Validates the three required env vars (loud failure if any is missing).
2. Builds a CA bundle from your host keychain (so containers behind a corp
   TLS-inspecting proxy still verify Cloudflare and New Relic certs).
3. Starts four services: `target`, `sampler`, `evaluator`, `cloudflared`.
4. Waits up to 90s for the cloudflared tunnel and prints its public URL — you'll
   paste this into your alerting workflow.

```bash
./scripts/verify.sh phase-a
```

Expected: three `[OK]` lines (services running, webhook URL captured,
`ContainerSample` events visible in your account).

---

## The Contract

This is the surface your alerting must hit. It does **not** depend on which IaC
tool you use.

| What | Value |
|---|---|
| Target container name | `compound-alert-target` (set via image label, stable across runs) |
| NRQL event source | `ContainerSample` |
| Required NRQL filter | `WHERE containerName = 'compound-alert-target'` |
| CPU metric | `cpuPercent` (% of one core; multi-core saturation > 100%) |
| Memory metric | `memoryResidentSizeBytes` |
| Sampling cadence | every 5s (sampler service) |
| Webhook URL | the value of `var/webhook_url.txt` + `/webhook` (changes each `./scripts/up.sh`) |
| Webhook payload schema | [`contracts/payload-schema.json`](./contracts/payload-schema.json) |
| Allowed `signals` values | `"cpu_saturation"` and `"memory_saturation"` (exact strings) |

**Important constraint**: the schema's `signals` field lists which conditions are
contributing to a *single* incident. The evaluator grades based on what it sees in
that array — your design must put both signals into one payload on a real outage,
and one signal in the payload on noise.

---

## Author your alerting

You decide how to express it; the constraints below come from the contract above
and the GameDay's lesson.

1. **Two NRQL alert conditions**, both querying `ContainerSample` filtered by
   `containerName`. CPU threshold is up to you (the bundled scenarios saturate
   well past `> 80`); memory threshold likewise (the bundled outage scenario uses
   384 MB so anything < ~280 MB will fire).
2. **One alert policy** that groups both conditions into a **single incident** when
   both fire concurrently. With Terraform's `newrelic_alert_policy`, the relevant
   field is `incident_preference = "PER_POLICY"`. Other tools have an equivalent.
3. **One webhook destination** pointing at the URL from `var/webhook_url.txt`,
   suffixed with `/webhook`.
4. **One workflow** routing issues from your policy to the destination, with a
   payload template that produces a body conforming to
   [`contracts/payload-schema.json`](./contracts/payload-schema.json).

The `signals` array in the payload is the load-bearing field. The simplest design
is to name your conditions exactly `cpu_saturation` and `memory_saturation`, then
have the template emit each violating condition's name into the array.

Drop your IaC into `solutions/me/` (gitignored, so it's safe to commit your repo
fork without leaking credentials). The reference solution at
`solutions/reference/terraform/` is what we use to grade — read it AFTER you finish.

---

## Run the scenarios and check your design

```bash
# Outage: CPU + memory both saturate. Expect PASSED.
./scenarios/outage.sh
sleep 90
./scripts/verify.sh phase-c

# Noise: CPU only. Expect FAILED.
./scenarios/noise.sh
sleep 90
./scripts/verify.sh phase-d
```

Each verifier reads `var/verdicts.log` and asserts the verdict, signal list, and
rationale match expectations.

---

## Interpreting verdicts

The evaluator emits one of four states per incoming webhook:

| Verdict | What it means | What to fix |
|---|---|---|
| `PASSED` | Single payload listed both `cpu_saturation` and `memory_saturation` | nothing — your design is right |
| `FAILED` | Single payload listed only one signal | check whether the missing signal's alert condition fired and was attached to the same incident |
| `REJECTED` | Payload didn't conform to the in-repo JSON Schema | the rejection error names the violated field; usually a payload-template typo |
| `TIMEOUT` (manual) | No payload arrived after a scenario ran | usually webhook URL drift (cloudflared rotated; re-apply IaC) or a workflow filter mismatch |

`var/verdicts.log` is the canonical record; `docker compose logs evaluator` shows
the same data plus rejection reasons.

---

## Tear-down

```bash
# 1. Remove your alerting from New Relic (with whichever IaC you used)
cd solutions/reference/terraform   # or solutions/me/...
terraform destroy
cd ../../..

# 2. Stop the local stack
./scripts/down.sh
```

---

## Troubleshooting

**Cloudflared URL rotates on every `up.sh`.** That's how the free quick-tunnel
works. Re-apply your IaC with the new URL each time you bring the stack up.
`./scripts/verify.sh phase-b` checks Terraform's destination URL against the live
URL and fails fast if they've drifted.

**Behind a corp TLS-inspecting proxy?** `scripts/lib/build-ca-bundle.sh` extracts
your host's trust roots into `var/ca-bundle.pem` and the compose stack mounts it
into `cloudflared` and the sampler. If your proxy uses a CA that isn't in the
System keychain, add it there and re-run `./scripts/up.sh`.

**Cloudflared can't establish a tunnel.** The default QUIC transport (UDP) is
blocked by some corp firewalls; the stack already passes `--protocol http2` to
fall back to TLS-over-TCP/443. If that's also blocked, swap the exposure to
ngrok or tailscale funnel.

**`phase-a` fails on the NRQL check.** The sampler can take 30–60s after start to
ship its first batch. If still empty after a minute, check
`docker compose logs sampler` — you should see periodic
`sample cpu=X% rss=YMB` lines.

**Verdict log empty after running a scenario.** Most common: NR's notifications are
failing because the workflow's destination URL doesn't match the live tunnel URL.
Run `./scripts/verify.sh phase-b`. If the tunnel URL is fine, query
`FROM NrAiNotification SELECT * SINCE 10 minutes ago` in the NR UI to see
delivery status.

**Outage produces FAILED with only `cpu_saturation` instead of PASSED.** This
shows up when scenarios are chained tightly: a still-active `cpu_saturation`
incident from a recent `noise.sh` keeps NR's grouping window from accumulating
the outage's `memory_saturation` into the same issue, so the workflow fires with
only one signal. Two ways to avoid it:
- **Run `outage` first**, then `noise` (this is the order `phase-e` uses).
- **If you must run `noise` then `outage`**, wait long enough between them for
  NR's grouping window to expire (~5 minutes after the noise incident closes),
  or `./scripts/down.sh && ./scripts/up.sh` and re-`terraform apply` between
  scenarios for a hard reset.

---

## Repository layout

```text
.
├── docker-compose.yml             # the four-service local stack
├── .env.example                   # placeholders only; copy to .env
├── contracts/payload-schema.json  # the alert→evaluator schema (single source of truth)
├── scaffolding/
│   ├── target/                    # alpine + stress-ng container
│   ├── evaluator/                 # FastAPI service + tests
│   └── sampler/                   # ContainerSample shipper (Docker stats → NR)
├── scenarios/                     # noise.sh, outage.sh
├── solutions/
│   ├── reference/                 # known-good Terraform; DO NOT PEEK
│   └── me/                        # your IaC goes here (gitignored)
├── scripts/
│   ├── up.sh, down.sh             # bring-up / tear-down
│   ├── verify.sh                  # per-phase Definition-of-Done checks
│   └── test-webhook.sh            # POST a synthetic payload to confirm the local pipe
└── specs/001-compound-alert-demo/ # spec, plan, tasks, contracts, quickstart
```

The constitution at `.specify/memory/constitution.md` is the project's set of
non-negotiable rules. Read it before sending PRs.
