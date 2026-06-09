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


def cpu_percent(stats: dict[str, Any]) -> float:
    """Standard Docker cpuPercent formula: delta of container CPU over delta of
    system CPU, scaled by number of online CPUs."""
    cpu = stats.get("cpu_stats", {})
    pre = stats.get("precpu_stats", {})

    cpu_delta = cpu.get("cpu_usage", {}).get("total_usage", 0) - pre.get(
        "cpu_usage", {}
    ).get("total_usage", 0)
    sys_delta = cpu.get("system_cpu_usage", 0) - pre.get("system_cpu_usage", 0)
    online = (
        cpu.get("online_cpus")
        or len(cpu.get("cpu_usage", {}).get("percpu_usage") or [])
        or 1
    )

    if sys_delta > 0 and cpu_delta > 0:
        return round((cpu_delta / sys_delta) * online * 100.0, 3)
    return 0.0


def memory_rss(stats: dict[str, Any]) -> int:
    """RSS-equivalent: usage minus inactive_file (cgroups v2 norm)."""
    mem = stats.get("memory_stats", {})
    usage = int(mem.get("usage") or 0)
    inactive = int((mem.get("stats") or {}).get("inactive_file") or 0)
    return max(usage - inactive, 0)


def memory_limit(stats: dict[str, Any]) -> int:
    return int((stats.get("memory_stats") or {}).get("limit") or 0)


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
