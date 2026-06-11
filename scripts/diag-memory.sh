#!/usr/bin/env bash
# Diagnostic: did memory cross the alert threshold during the most recent outage?
# Queries NR for a TIMESERIES of max(cpuPercent) and max(memoryResidentSizeBytes)
# on the target container over the last 15 minutes.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
. "${REPO_ROOT}/scripts/lib/env.sh"

NRQL="FROM ContainerSample SELECT max(memoryResidentSizeBytes), max(cpuPercent) WHERE containerName = 'compound-alert-target' SINCE 15 minutes ago TIMESERIES 30 seconds"

BODY=$(jq -nc \
  --arg acct "${NEW_RELIC_ACCOUNT_ID}" \
  --arg q "${NRQL}" \
  '{query: ("{ actor { account(id: " + $acct + ") { nrql(query: \"" + $q + "\") { results } } } }")}')

curl -s -X POST https://api.newrelic.com/graphql \
  -H "API-Key: ${NEW_RELIC_USER_API_KEY}" \
  -H 'Content-Type: application/json' \
  -d "${BODY}" \
  | python3 -m json.tool
