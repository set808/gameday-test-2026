#!/usr/bin/env bash
# Per-phase verification commands (Constitution Principle II).
# Each phase command exits 0 on success and prints "[OK] ..." lines. The next
# implementation phase MUST NOT begin until the prior phase's verify exits 0.
#
# Usage: ./scripts/verify.sh phase-a
#        ./scripts/verify.sh phase-b
#        ./scripts/verify.sh phase-c
#        ./scripts/verify.sh phase-d
#        ./scripts/verify.sh phase-e

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

usage() {
  cat >&2 <<EOF
verify.sh <phase>

Phases:
  phase-a   scaffolding running, webhook URL captured, ContainerSample visible
  phase-b   reference Terraform applied: alert conditions, policy, workflow
  phase-c   outage scenario produced PASSED verdict
  phase-d   noise scenario produced FAILED verdict
  phase-e   first-time-participant reproducibility runbook
EOF
  exit 2
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

require_env() {
  # shellcheck disable=SC1091
  . "${REPO_ROOT}/scripts/lib/env.sh"
}

last_verdict_json() {
  # Returns the BEST verdict for the most recent incident in the log.
  #
  # New Relic's workflow fires multiple times for a single incident as new
  # conditions accumulate into the same issue. For an outage, the first
  # delivery typically arrives with only CPU (FAILED) and a second delivery
  # ~2-3 minutes later arrives with both signals (PASSED). We treat the
  # incident's COMPOUND state as the authority: if any delivery for the most
  # recent incident_id is PASSED, return that one.
  local log="${REPO_ROOT}/var/verdicts.log"
  if [ ! -s "${log}" ]; then
    echo "[verify] ERROR: ${log} is missing or empty" >&2
    return 1
  fi
  local last_id
  last_id=$(tail -n 1 "${log}" | jq -r '.incident_id // empty')
  if [ -z "${last_id}" ]; then
    tail -n 1 "${log}"
    return 0
  fi
  local for_incident
  for_incident=$(grep -F "\"incident_id\": \"${last_id}\"" "${log}")
  local passed
  passed=$(echo "${for_incident}" | grep '"verdict": "PASSED"' | tail -n 1 || true)
  if [ -n "${passed}" ]; then
    echo "${passed}"
  else
    echo "${for_incident}" | tail -n 1
  fi
}

nrql_count() {
  # Args: $1 = NRQL string. Returns count from `SELECT count(*)`.
  local nrql="$1"
  local query
  query=$(jq -nc --arg q "${nrql}" --arg acct "${NEW_RELIC_ACCOUNT_ID}" \
    '{query: ("{ actor { account(id: " + $acct + ") { nrql(query: \"" + $q + "\") { results } } } }")}')
  curl -s -X POST https://api.newrelic.com/graphql \
    -H "API-Key: ${NEW_RELIC_USER_API_KEY}" \
    -H "Content-Type: application/json" \
    -d "${query}" \
    | jq -r '.data.actor.account.nrql.results[0].count // 0'
}

# ---------------------------------------------------------------------------
# Phase A — scaffolding bring-up verified end-to-end
# ---------------------------------------------------------------------------

phase_a() {
  require_env

  # 1. Services running
  local running
  running=$(docker compose ps --status running --services 2>/dev/null | sort | tr '\n' ' ')
  for svc in cloudflared evaluator sampler target; do
    case " ${running} " in
      *" ${svc} "*) ;;
      *) echo "[verify] phase-a FAIL: service '${svc}' not running" >&2; return 1 ;;
    esac
  done
  echo "[OK] services running: target, sampler, evaluator, cloudflared"

  # 2. Webhook URL captured
  local url_file="${REPO_ROOT}/var/webhook_url.txt"
  if [ ! -s "${url_file}" ]; then
    echo "[verify] phase-a FAIL: ${url_file} missing or empty" >&2
    return 1
  fi
  local url
  url=$(tr -d '[:space:]' < "${url_file}")
  case "${url}" in
    https://*.trycloudflare.com) ;;
    *) echo "[verify] phase-a FAIL: webhook URL malformed: ${url}" >&2; return 1 ;;
  esac
  echo "[OK] webhook URL captured: ${url}"

  # 3. ContainerSample visible for the target
  local count
  count=$(nrql_count "FROM ContainerSample SELECT count(*) WHERE containerName = 'compound-alert-target' SINCE 2 minutes ago")
  if [ -z "${count}" ] || [ "${count}" = "0" ] || [ "${count}" = "null" ]; then
    echo "[verify] phase-a FAIL: no ContainerSample rows for compound-alert-target in last 2m" >&2
    echo "[verify] (allow ~60s after up.sh completes for first samples to land)" >&2
    return 1
  fi
  echo "[OK] ContainerSample for containerName=compound-alert-target visible (${count} rows in last 2m)"
}

# ---------------------------------------------------------------------------
# Phase B — participant solution applied to New Relic
# ---------------------------------------------------------------------------

phase_b() {
  require_env

  local url_file="${REPO_ROOT}/var/webhook_url.txt"
  if [ ! -s "${url_file}" ]; then
    echo "[verify] phase-b FAIL: ${url_file} missing; run ./scripts/up.sh first" >&2
    return 1
  fi
  local expected_url
  expected_url=$(tr -d '[:space:]' < "${url_file}")"/webhook"

  # Conditions: at least 2 NRQL conditions exist whose query references
  # ContainerSample and containerName.
  local conds_query
  conds_query=$(jq -nc --arg acct "${NEW_RELIC_ACCOUNT_ID}" \
    '{query: ("{ actor { account(id: " + $acct + ") { alerts { nrqlConditionsSearch(searchCriteria: {nameLike: \"saturation\"}) { nrqlConditions { id name nrql { query } } } } } } }")}')
  local conds_resp
  conds_resp=$(curl -sS -X POST https://api.newrelic.com/graphql \
    -H "API-Key: ${NEW_RELIC_USER_API_KEY}" \
    -H "Content-Type: application/json" \
    -d "${conds_query}")
  local container_count
  container_count=$(echo "${conds_resp}" | jq '[.data.actor.account.alerts.nrqlConditionsSearch.nrqlConditions[] | select(.nrql.query | test("ContainerSample") and test("containerName"))] | length')
  if [ -z "${container_count}" ] || [ "${container_count}" -lt 2 ]; then
    echo "[verify] phase-b FAIL: expected >=2 NRQL conditions on ContainerSample/containerName, found ${container_count:-0}" >&2
    return 1
  fi
  echo "[OK] alert conditions: ${container_count} on ContainerSample filtered by containerName"

  # Destination: a WEBHOOK destination's URL property matches the expected URL.
  local dests_query
  dests_query=$(jq -nc --arg acct "${NEW_RELIC_ACCOUNT_ID}" \
    '{query: ("{ actor { account(id: " + $acct + ") { aiNotifications { destinations(filters: {type: WEBHOOK}) { entities { id name properties { key value } } } } } } }")}')
  local dests_resp
  dests_resp=$(curl -sS -X POST https://api.newrelic.com/graphql \
    -H "API-Key: ${NEW_RELIC_USER_API_KEY}" \
    -H "Content-Type: application/json" \
    -d "${dests_query}")
  local match
  match=$(echo "${dests_resp}" | jq -r --arg url "${expected_url}" \
    '[.data.actor.account.aiNotifications.destinations.entities[] | .properties[] | select(.key == "url" and .value == $url)] | length')
  if [ -z "${match}" ] || [ "${match}" -eq 0 ]; then
    echo "[verify] phase-b FAIL: no WEBHOOK destination URL matches ${expected_url}" >&2
    echo "[verify] (re-apply Terraform after each ./scripts/up.sh; the URL changes per run.)" >&2
    return 1
  fi
  echo "[OK] webhook destination URL matches captured tunnel URL"
}

# ---------------------------------------------------------------------------
# Phase C/D — verdict assertions against var/verdicts.log
# ---------------------------------------------------------------------------

assert_last_verdict() {
  # Args: $1 = expected verdict ("PASSED"|"FAILED")
  #       $2 = expected JSON array of signals_seen, sorted (e.g. '["cpu_saturation","memory_saturation"]')
  #       $3 = optional rationale substring
  local want_verdict="$1"
  local want_seen="$2"
  local want_rationale="${3:-}"

  local line
  line=$(last_verdict_json) || return 1

  local got_verdict got_seen got_missing got_rationale
  got_verdict=$(echo "${line}" | jq -r '.verdict')
  got_seen=$(echo "${line}" | jq -c '.signals_seen | sort')
  got_missing=$(echo "${line}" | jq -c '.signals_missing | sort')
  got_rationale=$(echo "${line}" | jq -r '.rationale')

  if [ "${got_verdict}" != "${want_verdict}" ]; then
    echo "[verify] FAIL: verdict ${got_verdict} != ${want_verdict}" >&2
    echo "  full record: ${line}" >&2
    return 1
  fi
  echo "[OK] last verdict: ${got_verdict}"

  if [ "${got_seen}" != "${want_seen}" ]; then
    echo "[verify] FAIL: signals_seen ${got_seen} != ${want_seen}" >&2
    return 1
  fi
  echo "[OK] signals_seen: ${got_seen}"

  if [ -n "${want_rationale}" ]; then
    if ! echo "${got_rationale}" | grep -qiF "${want_rationale}"; then
      echo "[verify] FAIL: rationale missing substring '${want_rationale}'" >&2
      echo "  got: ${got_rationale}" >&2
      return 1
    fi
    echo "[OK] rationale contains: ${want_rationale}"
  fi

  echo "[OK] signals_missing: ${got_missing}"
}

phase_c() {
  assert_last_verdict "PASSED" '["cpu_saturation","memory_saturation"]'
}

phase_d() {
  assert_last_verdict "FAILED" '["cpu_saturation"]' "memory not elevated"
}

# ---------------------------------------------------------------------------
# Phase E — first-time-participant runbook (pending)
# ---------------------------------------------------------------------------

phase_e() {
  cat <<EOF
============================================================
phase-e: first-time-participant reproducibility runbook

Walks the full GameDay flow:
  1. Confirms scaffolding is healthy (phase-a).
  2. Reminds you to apply YOUR OWN IaC from solutions/me/ (NOT
     solutions/reference/). Soft-checks that solutions/reference/
     hasn't been edited since the last commit.
  3. Runs the OUTAGE scenario first (clean state -> both signals
     correlate into one issue -> PASSED).
  4. Then runs the NOISE scenario (CPU only -> FAILED).

Order matters: running noise first leaves a still-firing
cpu_saturation incident open in New Relic's grouping window, which
prevents outage's later memory_saturation from accumulating into the
same issue. Outage-first sidesteps that.

This phase has manual gates; it is NOT meant to run unattended.
============================================================
EOF

  echo "[phase-e] step 1: phase-a"
  phase_a || { echo "[phase-e] FAIL: scaffolding isn't ready" >&2; return 1; }

  if command -v git >/dev/null 2>&1 \
     && git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if ! git -C "${REPO_ROOT}" diff --quiet -- solutions/reference 2>/dev/null \
       || ! git -C "${REPO_ROOT}" diff --quiet --cached -- solutions/reference 2>/dev/null; then
      echo "[phase-e] WARNING: solutions/reference/ has uncommitted edits;" >&2
      echo "[phase-e] you may have peeked. This is a soft check." >&2
    fi
  fi

  cat <<EOF

[phase-e] step 2: apply YOUR alerting design

  Apply your IaC from solutions/me/ now. When you've applied it and
  the destination URL points at $(cat "${REPO_ROOT}/var/webhook_url.txt" 2>/dev/null || echo '<no URL captured>'),
  press Enter to continue. Ctrl-C to abort.
EOF
  read -r _

  echo "[phase-e] step 3: run outage scenario (clean state), assert PASSED"
  "${REPO_ROOT}/scenarios/outage.sh" || true
  # 240s is calibrated for NR's two-delivery pattern: the workflow fires once
  # when the first condition opens the issue, and a second time when the second
  # condition accumulates into the same issue. The compound (PASSED) verdict
  # arrives in that second delivery, typically 2-3 minutes after the first.
  echo "[phase-e] waiting 240s for both deliveries (NR re-fires the workflow as conditions accumulate)..."
  sleep 240
  phase_c || { echo "[phase-e] FAIL: outage did not produce PASSED" >&2; return 1; }

  echo "[phase-e] step 4: run noise scenario, assert FAILED"
  "${REPO_ROOT}/scenarios/noise.sh" || true
  # 240s is calibrated for NR's two-delivery pattern: the workflow fires once
  # when the first condition opens the issue, and a second time when the second
  # condition accumulates into the same issue. The compound (PASSED) verdict
  # arrives in that second delivery, typically 2-3 minutes after the first.
  echo "[phase-e] waiting 240s for both deliveries (NR re-fires the workflow as conditions accumulate)..."
  sleep 240
  phase_d || { echo "[phase-e] FAIL: noise did not produce FAILED" >&2; return 1; }

  echo ""
  echo "[OK] phase-e: both verdicts produced; the demo is reproducible from your design."
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------

case "${1:-}" in
  phase-a) phase_a ;;
  phase-b) phase_b ;;
  phase-c) phase_c ;;
  phase-d) phase_d ;;
  phase-e) phase_e ;;
  *) usage ;;
esac
