#!/usr/bin/env bash
# Inspect NR's incidents and issues from the last 15 minutes:
# how many fired, which conditions, how they grouped (or didn't).

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
. "${REPO_ROOT}/scripts/lib/env.sh"

q1="FROM NrAiIncident SELECT count(*) SINCE 15 minutes ago FACET conditionName, event"
q2="FROM NrAiIssue SELECT issueId, title, accumulations.conditionName, event SINCE 15 minutes ago LIMIT 20"
q3="FROM NrAiNotification SELECT timestamp, status, statusCode, error WHERE type = 'WEBHOOK' SINCE 15 minutes ago LIMIT 20"

post() {
  local nrql="$1"
  jq -nc \
    --arg acct "${NEW_RELIC_ACCOUNT_ID}" \
    --arg q "${nrql}" \
    '{query: ("{ actor { account(id: " + $acct + ") { nrql(query: \"" + $q + "\") { results } } } }")}' \
  | curl -s -X POST https://api.newrelic.com/graphql \
      -H "API-Key: ${NEW_RELIC_USER_API_KEY}" \
      -H 'Content-Type: application/json' \
      -d @- \
  | python3 -m json.tool
}

echo "=== Incidents by condition (open/close events) ==="
post "${q1}"
echo ""
echo "=== Issues (the workflow trigger) ==="
post "${q2}"
echo ""
echo "=== Webhook delivery attempts ==="
post "${q3}"
