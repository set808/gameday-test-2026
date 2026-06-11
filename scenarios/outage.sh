#!/usr/bin/env bash
# Outage scenario: drives BOTH CPU and memory of the target container above
# their respective alert thresholds at the same time. Constitution III: all
# stress-ng knobs are absolute integers/bytes; the target's worst-case
# resource usage is bounded by docker-compose.yml's resource limits.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

CPU_WORKERS=4
VM_WORKERS=1
VM_BYTES="384M"
DURATION="180s"

cat <<EOF
============================================================
[outage] driving CPU + memory above threshold for ${DURATION}
[outage]   --cpu        ${CPU_WORKERS}
[outage]   --vm         ${VM_WORKERS}
[outage]   --vm-bytes   ${VM_BYTES}
[outage] expect: PASSED verdict ~30-90s after stress-ng starts.
[outage] tail:   docker compose logs -f evaluator
============================================================
EOF

if ! docker compose ps --status running --services 2>/dev/null | grep -q '^target$'; then
  echo "[outage] ERROR: target service is not running. Run ./scripts/up.sh first." >&2
  exit 1
fi

docker compose exec -T target \
  stress-ng \
    --cpu "${CPU_WORKERS}" \
    --vm "${VM_WORKERS}" \
    --vm-bytes "${VM_BYTES}" \
    -t "${DURATION}"
