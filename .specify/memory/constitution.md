<!--
Sync Impact Report
==================
Version change: (uninitialized template) → 1.0.0
Bump rationale: Initial ratification — all template placeholders replaced with concrete principles for the local New Relic GameDay demo.

Principles defined (initial set, no renames):
- I. Everything as Code
- II. Verifiable Phases
- III. Bounded, Safe Load Generation
- IV. Consistent Telemetry Contract
- V. Credential Hygiene

Added sections:
- Operational Constraints
- Development Workflow
- Governance

Removed sections: none.

Templates / artifacts checked for alignment:
- ✅ .specify/templates/plan-template.md — generic "Constitution Check" gate; principles map cleanly (no edits required).
- ✅ .specify/templates/spec-template.md — generic; no principle-specific sections needed.
- ✅ .specify/templates/tasks-template.md — generic phase structure already supports per-phase verification (Principle II).
- ✅ .specify/templates/checklist-template.md — generic; no edits required.
- ⚠ README.md / docs/quickstart.md — not present yet; principles will apply when authored.

Deferred TODOs: none.
-->

# Local New Relic GameDay Demo Constitution

## Core Principles

### I. Everything as Code

All infrastructure, container, agent, and observability configuration MUST be defined as code in this
repository and version-controlled. This includes alerts, dashboards, workflows, destinations, NRQL
queries, container limits, and load-generation parameters. No setup step may instruct an operator to
"click in the New Relic UI" or "run this in the AWS console." The choice of IaC tool (Terraform,
Pulumi, shell + API calls, etc.) is open, but whatever tool is chosen, its inputs MUST live in the
repo and reproduce the environment from a clean checkout.

**Rationale**: A GameDay is only credible if it can be torn down and rebuilt deterministically. Hand-built
state silently drifts and cannot be reviewed, diffed, or rolled back.

### II. Verifiable Phases

Every implementation phase MUST end with (a) an explicit Definition of Done and (b) at least one
copy-pasteable verification command (shell, `curl`, `nrql`, etc.) whose successful output proves the
DoD. Work MUST NOT advance to the next phase until the verification command passes on a clean run.
A phase that cannot be verified by command MUST be split until each part can.

**Rationale**: GameDay scenarios fail loudly only when wired correctly. Subjective "looks good" sign-off
hides broken telemetry until the live exercise, when there is no time to debug.

### III. Bounded, Safe Load Generation

The target workload MUST run under explicit CPU and memory limits (e.g. Docker `--cpus`, `--memory`,
or equivalent cgroup/Kubernetes limits) declared in code. Load-generation scripts MUST express
intensity in absolute units (number of workers, fixed bytes, fixed RPS) and MUST NOT use
host-relative percentages such as "50% of available CPU" or "all cores." Any new load knob MUST
document its absolute upper bound.

**Rationale**: The demo runs on participant laptops. Host-relative load has melted demo machines
before; bounded absolute load behaves identically across hardware and is safe to leave running.

### IV. Consistent Telemetry Contract

Alert conditions for the target container MUST query the `ContainerSample` event and filter by
`containerName` (not by host, image, or PID). The webhook payload sent on alert MUST conform to a
schema defined in code in this repository, and the eval server MUST validate incoming payloads
against that same schema and reject mismatches. Changes to the payload shape MUST update the schema
and the eval server in the same commit.

**Rationale**: The eval server is the scoring authority. If alerts and the eval server disagree on
payload shape — or alerts target the wrong entity dimension — scoring silently fails and the
GameDay produces no signal.

### V. Credential Hygiene

The New Relic ingest license key and the New Relic User API key MUST be treated as two distinct
credentials with different scopes; they MUST NOT be aliased, reused interchangeably, or referenced
under a single generic name like `NR_KEY`. Neither key, nor any account ID treated as sensitive,
MUST be hard-coded in source, committed to the repo, baked into container images, or printed in
logs. Both MUST be loaded at runtime from environment variables or a local `.env` file that is
gitignored. Example/template files MUST contain only placeholder values.

**Rationale**: Ingest keys and User API keys grant very different blast radii; conflating them is how
write-scope keys end up pasted into agent configs. Hard-coded keys leak through forks and demos.

## Operational Constraints

- **Local-first**: The demo MUST run end-to-end on a single participant laptop with Docker (or an
  equivalent container runtime). Cloud-only dependencies are out of scope.
- **Reproducibility**: A clean checkout plus documented prerequisites and the two credentials from
  Principle V MUST be sufficient to reach a passing verification command for every phase.
- **Tool neutrality**: No principle mandates a specific IaC tool, language, or container runtime;
  Principle I governs *that* configuration is code, not *which* tool produces it.

## Development Workflow

- Each phase delivered to participants MUST include: a one-line DoD, the verification command, and
  the expected successful output (or a regex/substring match).
- Pull requests touching alerts, webhook payloads, or the eval server MUST update the shared schema
  and both consumers in the same change set (Principle IV).
- Pull requests adding load knobs MUST state the absolute upper bound in the PR description and in
  the script itself (Principle III).
- Reviewers MUST reject any change that introduces hand-configured cloud state, host-relative load
  expressions, hard-coded credentials, or merged credential names (Principles I, III, V).

## Governance

This constitution supersedes ad-hoc conventions for this repository. Amendments require a pull
request that (a) updates this file, (b) bumps the version per the policy below, (c) updates the
Last Amended date, and (d) adjusts dependent templates and docs in the same change set.

**Versioning policy**:
- **MAJOR**: A principle is removed or its meaning is redefined in a backward-incompatible way.
- **MINOR**: A new principle or section is added, or existing guidance is materially expanded.
- **PATCH**: Wording, clarification, or typo fixes that do not change semantics.

**Compliance review**: Every PR description MUST note which principles were considered. Any
deviation MUST be called out explicitly and justified, or the PR rejected.

**Version**: 1.0.0 | **Ratified**: 2026-06-08 | **Last Amended**: 2026-06-08
