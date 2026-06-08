# Feature Specification: Compound Alert GameDay Demo

**Feature Branch**: `001-compound-alert-demo`

**Created**: 2026-06-08

**Status**: Draft

**Input**: User description: "Build a self-contained local demonstration that proves compound alerting beats single-signal alerting for resource saturation. A participant can run a 'noise' scenario that drives one resource (CPU) high on its own, and an 'outage' scenario that drives two resources (CPU and Memory) high together. An evaluator component receives the alert notification and renders a clear verdict: a single-signal event is reported as a FAILED evaluation (a false positive that a naive alert would have paged on), while a genuine two-signal event is reported as a PASSED evaluation (a high-confidence, actionable incident)."

**Refinement (post-clarification)**: The participant's exercise is to **author the alerting design
as code** — the alert conditions, the policy/incident-grouping design, the workflow, and the
destination — such that a real outage produces a single incident carrying both signals while noise
produces an incident carrying only one signal. The evaluator does not do its own time-window
correlation; it inspects the signal list inside whatever incident arrives and renders PASSED or
FAILED. The compound lesson lives in the alert design the participant submits.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Participant's design earns PASSED on outage (Priority: P1)

A GameDay participant has authored an alerting design (alert conditions, workflow, destination,
incident-grouping policy) as code, using the IaC tool of their choice, and applied it against
their New Relic account. With the local environment running, they invoke the **outage** scenario.
Their alert design groups the CPU and memory saturation signals into a single incident, the
incident is delivered to the evaluator via their workflow, and the evaluator emits a clearly
labeled **PASSED** verdict naming both signals.

**Why this priority**: This is the "you've solved the puzzle" moment that gives the GameDay its
payoff. It exercises every component in the loop and is the minimum slice that has educational
value. (US1 is also the slice that requires a known-good reference solution to exist in the repo
so the loop is demonstrably wireable end-to-end.)

**Independent Test**: A facilitator (or any user) applies the in-repo reference alerting design,
brings up the local environment, runs the outage scenario, and confirms a PASSED verdict naming
both CPU and memory.

**Acceptance Scenarios**:

1. **Given** an alert design that groups CPU and memory signals into the same incident has been
   applied to New Relic, **When** the participant runs the outage scenario, **Then** the evaluator
   emits a PASSED verdict listing both signals, the scenario name, and a timestamp.
2. **Given** the participant's alert design is incomplete (e.g., only the CPU condition is
   created), **When** the participant runs the outage scenario, **Then** the evaluator emits a
   FAILED verdict identifying which expected signal was missing, so the participant can fix their
   design.
3. **Given** the participant has not yet applied any alert design, **When** the participant runs
   the outage scenario, **Then** the evaluator surfaces a clear "no incident received" timeout
   state, not a stale or confusing verdict.

---

### User Story 2 - Participant's design earns FAILED on noise (Priority: P2)

With their alert design applied, the same participant runs the **noise** scenario. The scenario
drives only CPU above threshold; memory stays normal. Their alert design produces an incident
containing only the CPU signal, the evaluator receives it, and emits a clearly labeled **FAILED**
verdict explaining that a single-signal incident is exactly the false positive a naive alert
would have paged on.

**Why this priority**: This completes the contrast that justifies compound alerting. It also
guards against an over-eager design that would page on either signal alone (which would also
score FAILED here, telling the participant to tighten their grouping).

**Independent Test**: With US1's reference design applied, run the noise scenario and confirm the
evaluator emits a FAILED verdict citing CPU as the only signal seen.

**Acceptance Scenarios**:

1. **Given** the alert design from US1 is applied, **When** the participant runs the noise
   scenario, **Then** the evaluator emits a FAILED verdict listing CPU only, with a rationale
   noting "memory not elevated."
2. **Given** the participant's design opens *two* separate incidents (one per signal) on noise
   instead of one, **When** the noise scenario runs, **Then** each incident is graded separately
   as FAILED, so the participant sees that their grouping is too loose.
3. **Given** the noise scenario has finished and the incident has closed, **When** the participant
   runs the outage scenario immediately after, **Then** the next verdict is independent of the
   prior one (no carryover state in the evaluator).

---

### User Story 3 - First-time participant authors their own design from the README (Priority: P3)

A participant who has never seen the repository checks it out, supplies their two New Relic
credentials, runs the single bring-up command for the local environment, reads the README's
contract section (entity name, NRQL fields, payload schema, evaluator webhook URL), authors their
own alert design in their IaC tool of choice, applies it, and reproduces both the FAILED (noise)
and PASSED (outage) verdicts without asking the author any questions.

**Why this priority**: The demo is intended to be run by many people on many laptops. P3 because
US1 + US2 deliver the technical demonstration; US3 makes the exercise portable.

**Independent Test**: A reviewer who has not contributed clones the repo, follows only the README,
authors their own alerting (no peeking at the reference solution), and reaches both verdicts in
the documented time budget (see SC-001).

**Acceptance Scenarios**:

1. **Given** a fresh clone and the two credentials, **When** the participant runs the single
   bring-up command for the local scaffolding, **Then** the target container, infra agent, load
   scripts, and evaluator are all running and ready, with no console-driven configuration.
2. **Given** the README's contract section, **When** the participant writes alerting in any IaC
   tool, **Then** they have all the constants they need (containerName, NRQL event/field names,
   webhook URL, payload schema location) without having to read the scaffolding source.
3. **Given** the participant has applied their design, **When** they run the noise and outage
   scenarios in turn, **Then** they reach FAILED and PASSED verdicts without editing any
   scaffolding source files.

---

### Edge Cases

- **Webhook delivery delay or failure**: If the alert opens but no payload reaches the evaluator
  within a documented window, the evaluator MUST surface a clear timeout state (so the participant
  knows their workflow/destination wiring is broken, not their grouping).
- **Out-of-schema payload**: If a payload does not match the in-repo schema, the evaluator MUST
  reject it with an error citing the violated field, so contract drift cannot quietly flip
  verdicts.
- **Wrong container targeting**: If the participant's alert filters on host or image instead of
  `containerName`, the alert may not fire on the target's signals at all; the evaluator MUST make
  the resulting timeout distinguishable from a "fired but missing signals" outcome.
- **Two incidents instead of one on outage**: If the participant's design opens two separate
  single-signal incidents during outage rather than grouping them, each is graded FAILED; the
  evaluator MUST NOT merge incidents that arrive close together in time.
- **Missing credentials**: If either the ingest license key or the User API key is absent at
  bring-up, scaffolding MUST fail loudly with a message naming the missing variable.
- **Underpowered host**: At the documented minimum laptop spec, bounded load MUST still complete
  and the host MUST remain responsive.
- **Stale incident from a prior run**: If a previous incident is still open when a new scenario
  starts, the evaluator MUST treat the new incident as a separate evaluation.

## Requirements *(mandatory)*

### Scaffolding Requirements (provided by the repo)

- **FR-001**: The scaffolding MUST run end-to-end on a single participant laptop using a local
  container runtime, with no cloud-only dependency in the local mode.
- **FR-002**: The scaffolding MUST be brought up with a single documented command from a clean
  checkout, given only the two credentials.
- **FR-003**: The scaffolding MUST provide a **noise** scenario script that drives the target
  container's CPU above threshold while leaving memory below threshold.
- **FR-004**: The scaffolding MUST provide an **outage** scenario script that drives both CPU and
  memory of the target container above their thresholds at the same time.
- **FR-005**: Scenario scripts MUST express load intensity in absolute units (fixed worker count,
  fixed allocation size, fixed rate) and MUST NOT use host-relative percentages.
- **FR-006**: The target container MUST run under explicit, code-declared CPU and memory limits
  that bound its worst-case consumption regardless of host capacity.
- **FR-007**: The scaffolding MUST emit `ContainerSample` telemetry for the target with a stable
  `containerName` documented in the README, so participants can target it from NRQL.
- **FR-008**: The scaffolding MUST publish, in the repo, a JSON Schema for the alert webhook
  payload (event name, container name, list of signal identifiers, timestamps, scenario hint if
  available). This schema is the contract between the participant's workflow and the evaluator.
- **FR-009**: The evaluator MUST validate every incoming payload against the in-repo schema and
  MUST reject any non-conforming payload with an error that names the violated field.
- **FR-010**: The evaluator MUST emit a **PASSED** verdict if and only if a single received
  payload (i.e., a single incident) lists both the CPU-saturation and the memory-saturation
  signal identifiers.
- **FR-011**: The evaluator MUST emit a **FAILED** verdict for any payload listing only one of
  the two signals, including a rationale that names the missing signal.
- **FR-012**: Each verdict MUST be visible to the participant in a clearly labeled output
  containing verdict, scenario (when known), signals seen, signals missing, and timestamp.
- **FR-013**: The scaffolding MUST expose the evaluator's webhook URL to a New Relic workflow
  destination by some local-friendly means (tunnel, port-forward, polling proxy); the chosen
  mechanism MUST be documented and reachable from a single command.

### Participant-Solution Requirements (what participants author, as code)

- **FR-014**: The participant's alert design MUST be authored as code in an IaC tool of their
  choice and committed (or otherwise reproducible from a file) — never created by hand in the
  New Relic console.
- **FR-015**: Participant alert conditions MUST query the `ContainerSample` event and filter by
  `containerName`, not by host, image, or process identifier.
- **FR-016**: The participant's incident-grouping/workflow design MUST cause an outage (both
  signals saturating concurrently) to be delivered as a **single** payload listing both signal
  identifiers, and noise (one signal) to be delivered as a payload listing only that signal.
- **FR-017**: The participant's workflow destination MUST send the payload to the evaluator's
  documented webhook URL, with a body conforming to the in-repo schema (FR-008).

### Cross-Cutting Requirements

- **FR-018**: The New Relic ingest license key and User API key MUST be loaded from environment
  variables or a gitignored local file at runtime; neither MUST appear in source, container
  images, logs, or example files (which MUST contain only placeholders).
- **FR-019**: All scaffolding configuration (container, agent, scenarios, evaluator, schema, local
  exposure mechanism) MUST be declared in code in this repository; the README MUST NOT instruct
  the participant to perform any console-driven step for the scaffolding side.
- **FR-020**: Scaffolding provisioning logic MUST be isolated and parameterized such that a future
  CloudFormation redeploy to AWS does not require rewriting the scenario, schema, or evaluator
  logic. (Participants' alert designs are a separate code artifact and not bound by FR-020.)
- **FR-021**: A reference participant solution MUST exist in the repository (in a clearly
  separated location and documented as such) so a facilitator can pre-validate that the grader
  works end-to-end before a session.
- **FR-022**: The README MUST be sufficient for a first-time participant to reach both verdicts
  using only the documented commands and the contract (no source-reading required).
- **FR-023**: Each implementation phase MUST end with a copy-pasteable verification command and
  an expected successful output; the next phase MUST NOT begin until that command passes on a
  clean run.

### Key Entities

- **Target Container**: The workload under observation. Runs under code-declared CPU and memory
  limits. Emits `ContainerSample` telemetry tagged with a stable `containerName`.
- **Scenario**: A named load profile (noise or outage) with absolute, code-declared parameters.
- **Payload Schema**: The in-repo JSON Schema that defines the contract between the participant's
  workflow destination and the evaluator. Single source of truth for both sides.
- **Incident / Webhook Payload**: A single delivery from the participant's workflow to the
  evaluator carrying the list of signal identifiers grouped by the participant's alert design.
- **Evaluator**: The local grader. Validates payloads against the schema, applies the compound
  rule (PASSED iff both signals present), emits a verdict.
- **Verdict**: PASSED or FAILED, with scenario (if known), signals seen, signals missing, and
  timestamp.
- **Participant Solution**: The alert conditions, policy/grouping, workflow, and destination
  authored as code by the participant; the artifact under evaluation in the GameDay.
- **Reference Solution**: A known-good participant solution stored in the repo for facilitator
  pre-flight verification.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A first-time participant reaches both verdicts (FAILED on noise, PASSED on outage)
  in under 60 minutes from a fresh clone, using only the README and their IaC tool of choice.
- **SC-002**: With the reference solution applied, the noise scenario produces a FAILED verdict
  in five consecutive clean runs, with no false PASSED.
- **SC-003**: With the reference solution applied, the outage scenario produces a PASSED verdict
  in five consecutive clean runs, with no false FAILED.
- **SC-004**: The evaluator never emits PASSED on a payload listing only one signal, across all
  test runs (formal property of the compound rule).
- **SC-005**: Throughout both scenarios, the participant's laptop remains responsive enough to
  read terminal output and switch windows without visible stutter; the bounded load never exceeds
  its documented absolute ceiling.
- **SC-006**: The scaffolding's provisioning code can be re-targeted to AWS CloudFormation later
  without editing the scenario parameters, payload schema, or evaluator's compound rule —
  verified by code review against the documented separation boundary.
- **SC-007**: A verdict is emitted within 90 seconds of the alert opening (i.e., the evaluator
  receiving the payload), in 95% of clean runs.
- **SC-008**: A FAILED verdict on outage caused by an incomplete participant design names the
  missing signal in its rationale, so the participant can fix their design without reading
  evaluator source code.

## Assumptions

- The participant has a working local container runtime (Docker Desktop or equivalent) before
  bring-up.
- The participant has a New Relic account with both an ingest license key and a User API key,
  treated as two distinct credentials and never aliased.
- The participant has reliable internet connectivity throughout a demo run.
- The participant's laptop has at least 4 GB of free memory and 2 free CPU cores; the absolute
  load bounds in FR-005/FR-006 are calibrated against this floor.
- A propagation delay on the order of 30 to 60 seconds between metric ingest and alert firing is
  acceptable; this is not optimized in this iteration.
- Verdict delivery to the participant is via the evaluator's terminal/console output; a graphical
  UI is out of scope.
- Participants choose their own IaC tool (Terraform, Pulumi, shell + NerdGraph, etc.); the repo
  documents the contract, not the tool.
- The reference solution lives in the repo in a clearly separated location (e.g., a `solutions/`
  subtree) so participants can opt into seeing it after they have attempted the exercise; placing
  it on a separate branch is also acceptable.
- AWS CloudFormation deployment, multi-host operation, and any console-driven setup step are
  explicitly out of scope for this iteration.
