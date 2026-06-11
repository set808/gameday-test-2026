# Reference Terraform — AWS portability boundary

Constitution Principle I (Everything as Code) and the spec's SC-006 require that
the scaffolding's provisioning logic be portable to AWS via CloudFormation later,
without rewriting the alert NRQL, the webhook payload schema, the evaluator's
compound rule, or the scenario load parameters.

This document is the canonical map of which files would change under that port,
and which files stay byte-identical. A reviewer rejects any PR that would force
edits to a "must NOT change" file when the platform changes.

## Replaced for an AWS / CloudFormation port

These files are local-deployment-specific and would be replaced wholesale by the
CloudFormation equivalents (CFN templates, ECS task definitions, ALB listener,
ACM cert, etc.):

- `docker-compose.yml`
- `scaffolding/target/Dockerfile` (image registry / push pipeline differs; the
  contents likely stay the same but the build/deploy step changes)
- The cloudflared service in compose (replaced by an ALB or API Gateway)
- `scripts/up.sh`, `scripts/down.sh`, `scripts/lib/build-ca-bundle.sh`
- `scripts/verify.sh phase-a` (the "services running" check is platform-specific;
  the NRQL probe stays)

## Stays byte-identical across local and AWS

These files MUST NOT need to change to support an AWS port. Any PR that proposes
edits to these files for AWS-portability reasons should be redirected to the
list above.

- `contracts/payload-schema.json` — the alert→evaluator contract.
- `scaffolding/evaluator/` — the entire evaluator service (runs in Docker on
  laptop and in ECS / Fargate equivalently).
- `scaffolding/sampler/` — the sampler service (same reasoning).
- `scenarios/noise.sh`, `scenarios/outage.sh` — the absolute load parameters
  defined here are the demo's spec. Adjusting them for "AWS instance has more
  cores than a laptop" would break Constitution III.
- `solutions/reference/terraform/main.tf`'s alert conditions, policy,
  `notification_channel` payload template, and workflow filter. NRQL queries
  `ContainerSample` and that holds whether the agent runs on Docker Desktop or
  on EC2 / Fargate. Only `var.webhook_url` changes (it's a variable; the URL
  source changes from cloudflared to ALB).
- `solutions/reference/terraform/variables.tf` — no schema change anticipated.

## What this looks like in practice

For an AWS port:

1. Add `solutions/reference/cloudformation/` (or similar) with CFN templates for
   the four services and the ALB.
2. Replace `scripts/up.sh` with `scripts/up-aws.sh` that runs
   `aws cloudformation deploy`.
3. Adjust `var.webhook_url` to come from a CFN output instead of
   `var/webhook_url.txt`.
4. Everything else stays put.

If a future PR claims "AWS port required changing the evaluator's compound rule"
or "we had to rewrite the payload template," that's a constitution violation —
the boundary above didn't hold. Reviewers should reject such a PR.
