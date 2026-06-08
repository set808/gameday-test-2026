#!/usr/bin/env bash
# Builds a CA bundle that includes both the host's trust roots and any
# corp-installed CAs. Required when this stack runs on a laptop behind a
# TLS-inspecting proxy (Zscaler, Netskope, etc.) — containers don't inherit
# the host's keychain, so they'd otherwise reject the corp-CA-signed certs
# that the proxy substitutes for trycloudflare.com / collector.newrelic.com.

set -eu

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUNDLE="${REPO_ROOT}/var/ca-bundle.pem"
TMP="${BUNDLE}.tmp"

mkdir -p "$(dirname "${BUNDLE}")"

case "$(uname -s)" in
  Darwin)
    : > "${TMP}"
    # System keychain holds corp/MDM-installed CAs.
    security find-certificate -a -p /Library/Keychains/System.keychain >> "${TMP}" 2>/dev/null || true
    # Apple's system roots.
    security find-certificate -a -p /System/Library/Keychains/SystemRootCertificates.keychain >> "${TMP}" 2>/dev/null || true
    mv "${TMP}" "${BUNDLE}"
    ;;
  Linux)
    for f in /etc/ssl/certs/ca-certificates.crt \
             /etc/pki/tls/certs/ca-bundle.crt \
             /etc/ssl/cert.pem; do
      if [ -f "${f}" ]; then
        cp "${f}" "${BUNDLE}"
        break
      fi
    done
    if [ ! -s "${BUNDLE}" ]; then
      echo "[ca] ERROR: no CA bundle found at any expected Linux path" >&2
      exit 1
    fi
    ;;
  *)
    echo "[ca] WARN: unsupported OS '$(uname -s)'; writing empty bundle" >&2
    : > "${BUNDLE}"
    ;;
esac

CERT_COUNT="$(grep -c 'BEGIN CERTIFICATE' "${BUNDLE}" 2>/dev/null || echo 0)"
echo "[ca] wrote ${CERT_COUNT} certificates to ${BUNDLE}"
