#!/usr/bin/env bash
# Noise scenario: drives ONLY CPU above threshold; memory stays normal.
# Constitution III: stress-ng knobs are absolute integers; the target's
# worst-case resource usage is bounded by docker-compose.yml's limits.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

CPU_WORKERS=4
DURATION="180s"

cat <<EOF
============================================================
[noise] driving CPU above threshold (memory untouched) for ${DURATION}
[noise]   --cpu        ${CPU_WORKERS}
[noise] expect: FAILED verdict ~30-90s after stress-ng starts.
[noise] tail:  docker compose logs -f evaluator
============================================================
EOF

if ! docker compose ps --status running --services 2>/dev/null | grep -q '^target$'; then
  echo "[noise] ERROR: target service is not running. Run ./scripts/up.sh first." >&2
  exit 1
fi

docker compose exec -T target \
  stress-ng \
    --cpu "${CPU_WORKERS}" \
    -t "${DURATION}"
