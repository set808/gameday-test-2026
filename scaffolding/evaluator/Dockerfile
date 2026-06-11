FROM python:3.12-slim

WORKDIR /app

# Install evaluator package + runtime deps. The schema is mounted at runtime
# from the repo's contracts/ directory (Constitution IV: single source of truth).
COPY scaffolding/evaluator/pyproject.toml /app/pyproject.toml
COPY scaffolding/evaluator/src /app/src

RUN pip install --no-cache-dir .

ENV EVALUATOR_SCHEMA_PATH=/app/contracts/payload-schema.json \
    EVALUATOR_VERDICT_LOG=/app/var/verdicts.log

EXPOSE 8080

CMD ["uvicorn", "evaluator.app:app", "--host", "0.0.0.0", "--port", "8080"]
