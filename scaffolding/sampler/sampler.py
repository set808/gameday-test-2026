"""Polls the target container's cgroup files for CPU/memory and ships
`eventType: ContainerSample` events to New Relic's Insights collector.

Why cgroup-direct instead of the Docker stats API: under Rancher Desktop's
lima VM, `container.stats(stream=False)` returned an unchanging snapshot
where `cpu_usage.total_usage` and `memory_stats.usage` did not reflect
exec'd-process load — even though both `docker stats` (CLI) and the
container's own /sys/fs/cgroup files DID show real values. Reading cgroups
directly is what nri-docker would do too; we just use the correct path
layout (`/sys/fs/cgroup/docker/<id>/...`) instead of the broken default it
hardcodes.
"""

from __future__ import annotations

import json
import logging
import os
import sys
import time
from pathlib import Path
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
CGROUP_ROOT = Path(os.environ.get("HOST_CGROUP_ROOT", "/host/sys/fs/cgroup"))
INSIGHTS_URL = (
    f"https://insights-collector.newrelic.com/v1/accounts/{ACCOUNT_ID}/events"
)


def _read_int(p: Path) -> int:
    try:
        return int(p.read_text().strip())
    except (OSError, ValueError):
        return 0


def _read_kv(p: Path) -> dict[str, int]:
    out: dict[str, int] = {}
    try:
        for line in p.read_text().splitlines():
            parts = line.split()
            if len(parts) == 2:
                try:
                    out[parts[0]] = int(parts[1])
                except ValueError:
                    pass
    except OSError:
        pass
    return out


def cgroup_path(container_id: str) -> Path:
    """Locate the target's cgroup. Tries the Rancher / Docker-runtime layout
    first; falls back to systemd-style if needed."""
    candidates = [
        CGROUP_ROOT / "docker" / container_id,
        CGROUP_ROOT / "system.slice" / f"docker-{container_id}.scope",
        CGROUP_ROOT / f"docker-{container_id}.scope",
    ]
    for p in candidates:
        if (p / "cgroup.controllers").is_file():
            return p
    raise FileNotFoundError(
        f"could not locate cgroup for {container_id} under {CGROUP_ROOT}; "
        f"tried {candidates}"
    )


_cpu_state: dict[str, Any] = {"last_usage_ns": None, "last_at": None}


def cpu_percent(cgroup: Path) -> float:
    """Wall-time-delta cpuPercent in '% of one core' (so a container fully
    saturating 1.5 cores reads ~150%)."""
    stat = _read_kv(cgroup / "cpu.stat")
    usage_us = stat.get("usage_usec", 0)
    usage_ns = usage_us * 1000
    now = time.monotonic()

    last_ns = _cpu_state["last_usage_ns"]
    last_at = _cpu_state["last_at"]
    _cpu_state["last_usage_ns"] = usage_ns
    _cpu_state["last_at"] = now

    if last_ns is None or last_at is None:
        return 0.0

    cpu_delta_ns = usage_ns - last_ns
    wall_delta_ns = (now - last_at) * 1_000_000_000.0
    if wall_delta_ns <= 0 or cpu_delta_ns <= 0:
        return 0.0
    return round((cpu_delta_ns / wall_delta_ns) * 100.0, 3)


def memory_rss(cgroup: Path) -> int:
    """RSS-equivalent on cgroups v2: anon (preferred) or
    memory.current minus inactive_file."""
    mstat = _read_kv(cgroup / "memory.stat")
    if "anon" in mstat:
        return mstat["anon"]
    current = _read_int(cgroup / "memory.current")
    return max(current - mstat.get("inactive_file", 0), 0)


def memory_usage(cgroup: Path) -> int:
    return _read_int(cgroup / "memory.current")


def memory_limit(cgroup: Path) -> int:
    raw = (cgroup / "memory.max").read_text().strip() if (cgroup / "memory.max").exists() else ""
    if raw == "max" or not raw:
        return 0
    try:
        return int(raw)
    except ValueError:
        return 0


def build_event(name: str, cid: str, cgroup: Path) -> dict[str, Any]:
    rss = memory_rss(cgroup)
    usage = memory_usage(cgroup)
    limit = memory_limit(cgroup)
    return {
        "eventType": "ContainerSample",
        "containerName": name,
        "containerId": cid[:12],
        "cpuPercent": cpu_percent(cgroup),
        "memoryResidentSizeBytes": rss,
        "memoryUsageBytes": usage,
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
        "sampler starting: target=%s interval=%ss cgroup_root=%s endpoint=%s",
        TARGET,
        POLL_INTERVAL,
        CGROUP_ROOT,
        INSIGHTS_URL,
    )
    client = docker.DockerClient(base_url=DOCKER_BASE_URL)

    cached_cgroup: Path | None = None
    cached_cid: str | None = None

    while True:
        try:
            container = client.containers.get(TARGET)
            if container.status != "running":
                log.info("target %s status=%s; skipping", TARGET, container.status)
                cached_cgroup = None
                cached_cid = None
                time.sleep(POLL_INTERVAL)
                continue
            if cached_cid != container.id:
                cached_cgroup = cgroup_path(container.id)
                cached_cid = container.id
                log.info("target cgroup: %s", cached_cgroup)
            assert cached_cgroup is not None  # narrow for type checkers
            event = build_event(TARGET, container.id, cached_cgroup)
            log.info(
                "sample cpu=%.2f%% rss=%dMB",
                event["cpuPercent"],
                event["memoryResidentSizeBytes"] // (1024 * 1024),
            )
            post_events([event])
        except docker.errors.NotFound:
            log.info("target %s not found yet; will retry", TARGET)
            cached_cgroup = None
            cached_cid = None
        except FileNotFoundError as e:
            log.warning("%s", e)
            cached_cgroup = None
            cached_cid = None
        except docker.errors.APIError as e:
            log.warning("docker api error: %s", e)
        except Exception as e:  # noqa: BLE001
            log.exception("unexpected error: %s", e)
        time.sleep(POLL_INTERVAL)


if __name__ == "__main__":
    main()
