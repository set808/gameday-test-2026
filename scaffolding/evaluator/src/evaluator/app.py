"""FastAPI application: receives webhook payloads from the participant's
New Relic workflow, validates against the in-repo schema, applies the compound
rule, and emits a verdict to stdout + ./var/verdicts.log.
"""

from __future__ import annotations

import json
import logging
import os
from pathlib import Path

from fastapi import FastAPI, HTTPException
from fastapi.requests import Request

from evaluator.schema import SchemaValidator
from evaluator.verdict import decide

VERDICT_LOG_PATH = Path(os.getenv("EVALUATOR_VERDICT_LOG", "/app/var/verdicts.log"))

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("evaluator")

app = FastAPI(title="Compound Alert Evaluator", version="0.1.0")
validator = SchemaValidator()


@app.get("/healthz")
async def healthz() -> dict:
    return {"status": "ok", "schema": str(validator.path)}


@app.post("/webhook")
async def webhook(request: Request) -> dict:
    try:
        payload = await request.json()
    except json.JSONDecodeError as e:
        raise HTTPException(status_code=400, detail=f"invalid JSON: {e}")

    errors = validator.errors(payload)
    if errors:
        log.warning("REJECTED payload: %s", errors)
        raise HTTPException(
            status_code=400,
            detail={"verdict": "REJECTED", "errors": errors},
        )

    verdict = decide(payload)
    record = verdict.to_dict()
    log.info(
        "%s incident=%s scenario=%s seen=%s missing=%s",
        record["verdict"],
        record["incident_id"],
        record["scenario"],
        record["signals_seen"],
        record["signals_missing"],
    )

    VERDICT_LOG_PATH.parent.mkdir(parents=True, exist_ok=True)
    with VERDICT_LOG_PATH.open("a") as f:
        f.write(json.dumps(record) + "\n")

    return record
