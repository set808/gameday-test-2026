"""Polls Docker's stats API for the target container and ships
`eventType: ContainerSample` events to New Relic's Insights collector.

Replaces the New Relic Infrastructure agent's nri-docker integration in this
demo, which can't read cgroup paths on Rancher Desktop's lima VM. This
sampler uses the Docker API directly (already proven to work) and ingests
via insights-collector.newrelic.com (already proven to work).

The events emitted match the field names participant NRQL queries against:
    FROM ContainerSample SELECT average(cpuPercent) WHERE containerName = '<target>'
    FROM ContainerSample SELECT average(memoryResidentSizeBytes) ...
"""

from __future__ import annotations

import json
import logging
import os
import sys
import time
from typing import Any

import docker  # type: ignore[import-untyped]
import requests

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("sampler")


def _required(name: str) -> str:
    val = os.environ.get(name, "").strip()
    if not val:
        log.error("required env var %s is not set", name)
        sys.exit(1)
    return val


LICENSE_KEY = _required("NEW_RELIC_LICENSE_KEY")
ACCOUNT_ID = _required("NEW_RELIC_ACCOUNT_ID")
TARGET = os.environ.get("TARGET_CONTAINER_NAME", "compound-alert-target")
POLL_INTERVAL = float(os.environ.get("POLL_INTERVAL_SECONDS", "5"))
DOCKER_BASE_URL = os.environ.get("DOCKER_HOST", "unix:///var/run/docker.sock")
INSIGHTS_URL = (
    f"https://insights-collector.newrelic.com/v1/accounts/{ACCOUNT_ID}/events"
)


_cpu_state: dict[str, Any] = {"last_total_ns": None, "last_at": None}


def cpu_percent(stats: dict[str, Any]) -> float:
    """Wall-time-based cpuPercent: doesn't depend on the daemon populating
    `system_cpu_usage` (which Rancher's cgroups-v2 daemon does not, breaking
    the standard formula). Tracks our own previous sample's monotonic time and
    container total CPU usage, and computes:

        cpu% = (delta_total_ns / (wall_delta_s * online_cpus * 1e9)) * 100

    where the denominator is the maximum possible CPU-time the container could
    have spent during the elapsed wall window. First sample after startup
    returns 0 (no baseline yet).
    """
    cpu = stats.get("cpu_stats") or {}
    total_ns = int((cpu.get("cpu_usage") or {}).get("total_usage") or 0)
    online = int(
        cpu.get("online_cpus")
        or len((cpu.get("cpu_usage") or {}).get("percpu_usage") or [])
        or 1
    )
    now = time.monotonic()

    last_total = _cpu_state["last_total_ns"]
    last_at = _cpu_state["last_at"]
    _cpu_state["last_total_ns"] = total_ns
    _cpu_state["last_at"] = now

    if last_total is None or last_at is None:
        return 0.0

    cpu_delta_ns = total_ns - last_total
    wall_delta_ns = (now - last_at) * online * 1_000_000_000.0
    if wall_delta_ns <= 0 or cpu_delta_ns <= 0:
        return 0.0
    return round((cpu_delta_ns / wall_delta_ns) * 100.0, 3)


def memory_rss(stats: dict[str, Any]) -> int:
    """RSS-equivalent. cgroups v1 uses `usage - cache`; cgroups v2 uses
    `usage - inactive_file` (or `anon` directly, where present). Falls back
    to raw `usage` if no breakdown is available."""
    mem = stats.get("memory_stats") or {}
    usage = int(mem.get("usage") or 0)
    sub = mem.get("stats") or {}
    anon = int(sub.get("anon") or 0)
    if anon:
        return anon
    inactive = int(sub.get("inactive_file") or sub.get("total_inactive_file") or 0)
    cache = int(sub.get("cache") or sub.get("total_cache") or 0)
    return max(usage - max(inactive, cache), 0) or usage


def memory_limit(stats: dict[str, Any]) -> int:
    return int((stats.get("memory_stats") or {}).get("limit") or 0)


_dumped_once = False


def _maybe_dump(stats: dict[str, Any]) -> None:
    """One-shot raw dump of the stats keys so we can see what Rancher's daemon
    populates and what it doesn't. Helpful when fields are unexpectedly empty."""
    global _dumped_once
    if _dumped_once:
        return
    _dumped_once = True
    cpu = stats.get("cpu_stats") or {}
    mem = stats.get("memory_stats") or {}
    log.info(
        "stats sample shape: cpu_keys=%s cpu_usage_keys=%s online_cpus=%s "
        "memory_keys=%s memory_stats_keys=%s memory_usage=%s memory_limit=%s",
        sorted(cpu.keys()),
        sorted((cpu.get("cpu_usage") or {}).keys()),
        cpu.get("online_cpus"),
        sorted(mem.keys()),
        sorted((mem.get("stats") or {}).keys()),
        mem.get("usage"),
        mem.get("limit"),
    )


def build_event(name: str, cid: str, stats: dict[str, Any]) -> dict[str, Any]:
    rss = memory_rss(stats)
    limit = memory_limit(stats)
    return {
        "eventType": "ContainerSample",
        "containerName": name,
        "containerId": cid[:12],
        "cpuPercent": cpu_percent(stats),
        "memoryResidentSizeBytes": rss,
        "memoryUsageBytes": int(stats.get("memory_stats", {}).get("usage") or 0),
        "memoryUsageLimitBytes": limit,
        "memoryUsedPercent": round((rss / limit) * 100.0, 3) if limit else 0.0,
    }


def post_events(events: list[dict[str, Any]]) -> None:
    if not events:
        return
    try:
        r = requests.post(
            INSIGHTS_URL,
            headers={"Content-Type": "application/json", "Api-Key": LICENSE_KEY},
            data=json.dumps(events),
            timeout=10,
        )
        if r.status_code >= 400:
            log.warning("ingest %s: %s", r.status_code, r.text[:200])
        else:
            log.debug("ingest ok: %s events", len(events))
    except requests.RequestException as e:
        log.warning("ingest failed: %s", e)


def main() -> None:
    log.info(
        "sampler starting: target=%s interval=%ss endpoint=%s",
        TARGET,
        POLL_INTERVAL,
        INSIGHTS_URL,
    )
    client = docker.DockerClient(base_url=DOCKER_BASE_URL)

    while True:
        try:
            container = client.containers.get(TARGET)
            if container.status != "running":
                log.info("target %s status=%s; skipping", TARGET, container.status)
                time.sleep(POLL_INTERVAL)
                continue
            stats = container.stats(stream=False)
            _maybe_dump(stats)
            event = build_event(TARGET, container.id, stats)
            log.info(
                "sample cpu=%.2f%% rss=%dMB",
                event["cpuPercent"],
                event["memoryResidentSizeBytes"] // (1024 * 1024),
            )
            post_events([event])
        except docker.errors.NotFound:
            log.info("target %s not found yet; will retry", TARGET)
        except docker.errors.APIError as e:
            log.warning("docker api error: %s", e)
        except Exception as e:  # noqa: BLE001
            log.exception("unexpected error: %s", e)
        time.sleep(POLL_INTERVAL)


if __name__ == "__main__":
    main()
