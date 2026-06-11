#!/usr/bin/env bash
# Dump the most recent raw ContainerSample events for the target container.
# No aggregation — shows exactly what NR has ingested per sample.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
. "${REPO_ROOT}/scripts/lib/env.sh"

NRQL="FROM ContainerSample SELECT cpuPercent, memoryResidentSizeBytes, containerId, timestamp WHERE containerName = 'compound-alert-target' SINCE 15 minutes ago LIMIT 50"

BODY=$(jq -nc \
  --arg acct "${NEW_RELIC_ACCOUNT_ID}" \
  --arg q "${NRQL}" \
  '{query: ("{ actor { account(id: " + $acct + ") { nrql(query: \"" + $q + "\") { results } } } }")}')

curl -s -X POST https://api.newrelic.com/graphql \
  -H "API-Key: ${NEW_RELIC_USER_API_KEY}" \
  -H 'Content-Type: application/json' \
  -d "${BODY}" \
  | python3 -m json.tool
