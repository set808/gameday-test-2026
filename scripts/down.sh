#!/usr/bin/env bash
# Tear down the scaffolding stack and clear runtime artifacts.
# Does NOT touch the participant's New Relic state — use `terraform destroy`
# in solutions/<your>/terraform/ for that.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

echo "[down] stopping compose stack..."
docker compose down -v

rm -f "${REPO_ROOT}/var/webhook_url.txt" \
      "${REPO_ROOT}/var/cloudflared.log" \
      "${REPO_ROOT}/var/verdicts.log"

echo "[down] done."
