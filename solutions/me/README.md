# Your alerting solution lives here

This directory is gitignored — drop your IaC (Terraform, Pulumi, shell + NerdGraph,
whatever) here and run it from here. Nothing in this directory is committed to
the repository, so you don't need to scrub credentials before forking.

## What you need to author

Read **[The Contract](../../README.md#the-contract)** in the root README. The
short version:

- Two NRQL alert conditions on `ContainerSample` filtered by `containerName`
- One alert policy that groups both conditions into a single incident
- One webhook destination pointing at the URL from `var/webhook_url.txt` + `/webhook`
- One workflow routing issues from your policy to the destination
- A payload template that emits a body conforming to
  [`contracts/payload-schema.json`](../../contracts/payload-schema.json)

## Don't peek at `solutions/reference/`

There's a known-good Terraform solution at `../reference/terraform/` for facilitator
pre-flight. Reading it before you've attempted your own design defeats the
exercise. Stay in this directory while you're working.
