#!/usr/bin/env bash
# Validates that the three required New Relic credentials are present.
# Sourced by scripts/up.sh and any other entry point that needs them.
# Constitution Principle V: license key and User API key stay distinct
# and are loaded at runtime, never hard-coded.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [ -f "${REPO_ROOT}/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "${REPO_ROOT}/.env"
  set +a
fi

REQUIRED_VARS=(NEW_RELIC_LICENSE_KEY NEW_RELIC_USER_API_KEY NEW_RELIC_ACCOUNT_ID)
missing=()

for var in "${REQUIRED_VARS[@]}"; do
  value="${!var:-}"
  if [ -z "${value}" ] || [ "${value}" = "REPLACE_WITH_INGEST_LICENSE_KEY" ] \
     || [ "${value}" = "REPLACE_WITH_USER_API_KEY" ] \
     || [ "${value}" = "REPLACE_WITH_ACCOUNT_ID" ]; then
    missing+=("${var}")
  fi
done

if [ "${#missing[@]}" -ne 0 ]; then
  echo "[env] ERROR: required variable(s) missing or unset:" >&2
  for var in "${missing[@]}"; do
    echo "  - ${var}" >&2
  done
  echo "" >&2
  echo "[env] Copy .env.example to .env and fill in real values." >&2
  exit 1
fi

if [ "${NEW_RELIC_LICENSE_KEY}" = "${NEW_RELIC_USER_API_KEY}" ]; then
  echo "[env] ERROR: NEW_RELIC_LICENSE_KEY and NEW_RELIC_USER_API_KEY are equal." >&2
  echo "[env] These are two distinct credentials with different scopes; they MUST NOT be aliased." >&2
  exit 1
fi

export NEW_RELIC_LICENSE_KEY NEW_RELIC_USER_API_KEY NEW_RELIC_ACCOUNT_ID
