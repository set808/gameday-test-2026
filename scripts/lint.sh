#!/usr/bin/env bash
# Constitution-violation grep. Lightweight automated gate; the human review in
# CONTRIBUTING.md is the authoritative one. Exits non-zero on any hit.
#
# Scans only git-tracked files. Local-only state (your real .env, your real
# terraform.tfvars, editor backups) is gitignored and out of scope here — the
# guarantee is that NOTHING IN THE REPO leaks credentials or violates the
# constitution.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "[lint] not a git repo; skipping" >&2
  exit 0
fi

# Scope: the executable surface (code, configs, scripts, runtime contracts).
# Descriptive files — constitution, specs, README, CONTRIBUTING — describe what
# is forbidden by quoting forbidden patterns, so scanning them produces false
# positives. They get human review instead.
mapfile -t FILES < <(
  git ls-files \
    | grep -v -e '^\.env\.example$' \
              -e '^scripts/lint\.sh$' \
              -e '^CONTRIBUTING\.md$' \
              -e '^README\.md$' \
              -e '^\.specify/' \
              -e '^specs/' \
              -e '^solutions/.*README\.md$' \
              -e '^solutions/.*/README\.md$' \
              -e '\.example$' \
              -e '\.example\..*$' \
    || true
)

if [ "${#FILES[@]}" -eq 0 ]; then
  echo "[lint] no tracked files to scan" >&2
  exit 0
fi

violations=0

check() {
  # Args: $1 = label, $2 = pattern
  local label="$1"
  local pattern="$2"
  local hits
  hits=$(grep -HnE "${pattern}" "${FILES[@]}" 2>/dev/null || true)
  if [ -n "${hits}" ]; then
    echo "${hits}"
    echo ""
    echo "[lint] FAIL: ${label}"
    echo ""
    violations=$((violations + 1))
  fi
}

# Constitution III — host-relative knobs in load expressions or container limits.
check "host-relative CPU/load expressions" \
  '\$\(nproc\)|\$\(free|--cpu-load[[:space:]]*=?[[:space:]]*[0-9]+%|cpus:[[:space:]]*[0-9]+%'

# Constitution V — hard-coded New Relic key prefixes.
check "hard-coded NR keys (NRAA-/NRAK-/NRBA-/NRRA-) in tracked files" \
  '(NRAA|NRAK|NRBA|NRRA)-[A-Za-z0-9]{20,}'

# Constitution V — credentials unified under a generic name.
check "credentials unified under a generic name" \
  '\bNR_KEY\b|\bNEWRELIC_KEY\b'

# Constitution I — instructions to use a web console for the scaffolding side.
check "instructions to click in a console / web UI" \
  'click [^.]*(console|UI|portal)|navigate to [^.]*(console|UI|portal)|open the New Relic UI and'

if [ "${violations}" -eq 0 ]; then
  echo "[lint] OK: no constitution violations in tracked files"
  exit 0
fi

echo "[lint] ${violations} category(ies) flagged. See CONTRIBUTING.md for the rule each maps to."
exit 1
