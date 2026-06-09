#!/usr/bin/env bash
# Manually POSTs a well-formed outage payload to the live cloudflared URL
# and prints the response + the last verdict logged. Use to verify the
# pipe (tunnel -> evaluator -> schema -> verdict log) end-to-end without
# involving New Relic. If this passes and the NR-driven path still fails,
# the problem is in the alert/workflow/destination layer, not here.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
URL_FILE="${REPO_ROOT}/var/webhook_url.txt"

if [ ! -s "${URL_FILE}" ]; then
  echo "[test-webhook] ${URL_FILE} is missing or empty; run ./scripts/up.sh first" >&2
  exit 1
fi

URL="$(tr -d '[:space:]' < "${URL_FILE}")"

read -r -d '' PAYLOAD <<'JSON' || true
{"container_name":"compound-alert-target","incident_id":"manual-test","signals":["cpu_saturation","memory_saturation"],"opened_at":"2026-06-09T22:00:00Z"}
JSON

echo "[test-webhook] POST ${URL}/webhook"
echo "[test-webhook] payload: ${PAYLOAD}"
echo
curl --max-time 10 -i -X POST "${URL}/webhook" \
  -H 'Content-Type: application/json' \
  -d "${PAYLOAD}"
echo
echo
echo "[test-webhook] last verdict line in var/verdicts.log:"
tail -n 1 "${REPO_ROOT}/var/verdicts.log" 2>/dev/null || echo "(no verdicts yet)"
