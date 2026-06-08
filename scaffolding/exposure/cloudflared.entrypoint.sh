#!/bin/sh
# Boots a cloudflared "quick tunnel" (no account, no token) pointed at the
# evaluator container. Captures the public URL and writes it to
# /shared/webhook_url.txt so scripts/up.sh can read it from the host's ./var/.

set -eu

URL_FILE="/shared/webhook_url.txt"
LOG_FILE="/shared/cloudflared.log"

rm -f "${URL_FILE}"

# cloudflared writes the tunnel URL to stderr; tee to a logfile in the shared
# volume and run the URL extractor against the same file.
(
  cloudflared tunnel \
    --no-autoupdate \
    --url "http://evaluator:8080" 2>&1 \
    | tee "${LOG_FILE}"
) &
TUNNEL_PID=$!

# Poll the log for the trycloudflare.com URL. Give up after 60 seconds.
for _ in $(seq 1 60); do
  if [ -f "${LOG_FILE}" ]; then
    URL="$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "${LOG_FILE}" \
            | head -n 1 || true)"
    if [ -n "${URL}" ]; then
      echo "${URL}" > "${URL_FILE}"
      echo "[cloudflared] tunnel URL: ${URL}"
      break
    fi
  fi
  sleep 1
done

if [ ! -f "${URL_FILE}" ]; then
  echo "[cloudflared] ERROR: tunnel URL not advertised within 60s" >&2
  kill "${TUNNEL_PID}" 2>/dev/null || true
  exit 1
fi

# Hand control to the tunnel process so the container stays alive.
wait "${TUNNEL_PID}"
