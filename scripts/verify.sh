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
  local log="${REPO_ROOT}/var/verdicts.log"
  if [ ! -s "${log}" ]; then
    echo "[verify] ERROR: ${log} is missing or empty" >&2
    return 1
  fi
  tail -n 1 "${log}"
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
  for svc in agent cloudflared evaluator target; do
    case " ${running} " in
      *" ${svc} "*) ;;
      *) echo "[verify] phase-a FAIL: service '${svc}' not running" >&2; return 1 ;;
    esac
  done
  echo "[OK] services running: target, agent, evaluator, cloudflared"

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
# Phase B/C/D/E — implemented in later tasks
# ---------------------------------------------------------------------------

phase_b() { echo "[verify] phase-b not yet implemented" >&2; return 64; }
phase_c() { echo "[verify] phase-c not yet implemented" >&2; return 64; }
phase_d() { echo "[verify] phase-d not yet implemented" >&2; return 64; }
phase_e() { echo "[verify] phase-e not yet implemented" >&2; return 64; }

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
