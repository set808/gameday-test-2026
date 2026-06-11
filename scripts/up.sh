#!/usr/bin/env bash
# Single bring-up command for the scaffolding stack.
# Validates credentials (Constitution V), starts the four services, waits for
# the evaluator's health check and the cloudflared tunnel URL, and prints the
# URL the participant pastes into their workflow destination.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

# Validates the three required env vars and aborts on failure.
# shellcheck disable=SC1091
. "${REPO_ROOT}/scripts/lib/env.sh"

URL_FILE="${REPO_ROOT}/var/webhook_url.txt"
rm -f "${URL_FILE}"

# Build a CA bundle including any corp-installed CAs so the cloudflared and
# agent containers can verify TLS through a corp MITM proxy if one is active.
# Harmless when no proxy is in use.
bash "${REPO_ROOT}/scripts/lib/build-ca-bundle.sh"

echo "[up] starting compose stack..."
docker compose up -d --build

echo "[up] waiting for cloudflared to advertise the public URL (up to 90s)..."
URL=""
for _ in $(seq 1 90); do
  # cloudflared logs reference api.trycloudflare.com (its registration
  # endpoint) before the real quick-tunnel URL lands; exclude it explicitly.
  URL="$(docker compose logs cloudflared 2>&1 \
          | grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' \
          | grep -v '^https://api\.' \
          | head -n 1 || true)"
  if [ -n "${URL}" ]; then
    printf '%s\n' "${URL}" > "${URL_FILE}"
    echo ""
    echo "============================================================"
    echo "[up] READY"
    echo "[up] webhook URL: ${URL}"
    echo "[up] participants paste this into their workflow destination."
    echo "============================================================"
    exit 0
  fi
  sleep 1
done

echo "[up] ERROR: cloudflared did not advertise a URL within 90s." >&2
echo "[up] inspect logs with: docker compose logs cloudflared" >&2
exit 1
