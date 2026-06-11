# Contributing

This repository is the runtime for a New Relic GameDay exercise. Its constitution
at [`.specify/memory/constitution.md`](./.specify/memory/constitution.md) is the
set of rules that govern every change. Reviewers — these are the items that earn
a hard rejection.

## PR-time review checks

Each PR description must note which constitution principles were considered. A
deviation must be explicitly called out and justified, or the PR rejected.

### I. Everything as Code

- [ ] No step in any docs / scripts instructs the participant to "click in the
      New Relic UI" or any other web console for the scaffolding side.
- [ ] All NR-side state is declarative (Terraform, Pulumi, NerdGraph from a
      committed file, etc.) and lives in `solutions/`.
- [ ] All container / agent / scenario state lives in code under
      `docker-compose.yml`, `scaffolding/`, or `scenarios/`.

### II. Verifiable Phases

- [ ] If the PR adds a new implementation phase or exercise step, it adds a
      matching `scripts/verify.sh phase-<x>` subcommand with a copy-pasteable
      verification command and the expected `[OK]` output documented in
      `specs/.../quickstart.md` or this PR's description.

### III. Bounded, Safe Load Generation

- [ ] No host-relative load expressions: search for `%`, `$(nproc)`, `$(free`,
      `--cpu-load`, `--cpu-method` near load knobs. `scripts/lint.sh` runs this
      check.
- [ ] All `stress-ng` (or equivalent) flags use absolute integers and bytes. New
      load knobs document their absolute upper bound in the script's banner.
- [ ] Any new container has explicit `cpus:` / `memory:` limits in
      `docker-compose.yml`.

### IV. Consistent Telemetry Contract

- [ ] Alert NRQL queries `ContainerSample` filtered by `containerName`. No
      filtering by host, image, or PID.
- [ ] If the PR changes `contracts/payload-schema.json`, it updates the evaluator
      (`scaffolding/evaluator/`) AND the reference Terraform's payload template
      (`solutions/reference/terraform/main.tf`) in the SAME commit. No drift.

### V. Credential Hygiene

- [ ] `NEW_RELIC_LICENSE_KEY` (ingest) and `NEW_RELIC_USER_API_KEY` (admin) stay
      distinct names. No PR may unify them as `NR_KEY` or similar.
- [ ] No license/API key prefix (`NRAA-`, `NRAK-`, raw 40-char hex) appears
      anywhere outside `.env.example` or example/template files. `scripts/lint.sh`
      runs this check.
- [ ] `.env*` files (other than `.env.example`) stay gitignored.

## Running the linter locally

```bash
./scripts/lint.sh
```

Exits non-zero if any of the above grep-able violations are detected.

## Updating the constitution

If a principle changes, the constitution version must bump per the policy in its
Governance section, and the PR must update any dependent templates / docs in the
same change set.
