# Reference Solution — DO NOT PEEK during the GameDay

This directory contains a known-good participant solution for the compound
alert demo. **If you are participating, finish your own attempt first.**
Reading this beforehand defeats the purpose of the exercise.

The reference is here so a facilitator can pre-flight the grader and confirm
the scaffolding is wired correctly before a session.

## What's in this solution

`terraform/` — a working Terraform 1.6+ configuration using the
`newrelic/newrelic` provider. It creates:

- One alert **policy** with `incident_preference = "PER_POLICY"` (this is the
  load-bearing decision — it groups both saturation signals into a single
  incident on a real outage).
- Two NRQL alert **conditions** querying `ContainerSample` filtered by
  `containerName`. Their names exactly match the signal identifiers
  (`cpu_saturation`, `memory_saturation`) so the notification template
  doesn't need a lookup table.
- One webhook **notification destination** pointing at the evaluator's
  cloudflared URL (the one `./scripts/up.sh` printed).
- One **notification channel** with a payload template that emits a JSON
  body conformant to `contracts/payload-schema.json`.
- One **workflow** filtering on the policy and routing to the channel.

## Apply

```bash
cd solutions/reference/terraform
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: account_id, user_api_key, webhook_url
terraform init
terraform apply
```

`terraform apply` requires `NEW_RELIC_USER_API_KEY` semantics — paste the
value of that env var into `terraform.tfvars` (the file is gitignored).

## Re-apply after each bring-up

`./scripts/up.sh` issues a fresh `https://*.trycloudflare.com` URL on every
run. Update `webhook_url` in `terraform.tfvars` and `terraform apply` again.

## Destroy

```bash
cd solutions/reference/terraform
terraform destroy
```

This removes the policy, conditions, workflow, channel, and destination
from the New Relic account. The local Compose stack is unaffected.

## Notes for participants writing their own solution

The constraints that matter, all from `contracts/payload-schema.json` and
the constitution:

1. NRQL conditions MUST query `ContainerSample` and filter by
   `containerName`. Filters by host/image/PID won't fire on the target.
2. Both conditions MUST land in the **same incident** on outage. With
   `newrelic_alert_policy`, that's `incident_preference = "PER_POLICY"`.
3. The webhook payload MUST conform to `contracts/payload-schema.json`.
   The evaluator rejects non-conforming payloads with a `REJECTED` error
   that names the violated field.
4. The `signals` array uses the closed set
   `{"cpu_saturation", "memory_saturation"}`. Naming your conditions
   exactly these strings makes the template trivial; any other naming
   requires you to map them.
