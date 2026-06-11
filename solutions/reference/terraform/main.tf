# Reference participant solution for the Compound Alert GameDay demo.
#
# The compound logic lives in the policy + workflow design (Constitution
# Principle IV): incident_preference = "PER_POLICY" causes both saturation
# signals to land in a SINGLE incident when both conditions violate, and the
# notification_channel template renders both condition names into the
# `signals` array of a single payload that conforms to
# contracts/payload-schema.json.
#
# Participants are expected to read this AFTER they've attempted their own
# solution; the README in this directory says so explicitly.

terraform {
  required_version = ">= 1.6"
  required_providers {
    newrelic = {
      source  = "newrelic/newrelic"
      version = "~> 3.45"
    }
  }
}

provider "newrelic" {
  account_id = var.account_id
  api_key    = var.user_api_key
  region     = var.region
}

# ---------------------------------------------------------------------------
# Compound policy: PER_POLICY grouping is what makes both signals land in
# the SAME incident on a real outage.
# ---------------------------------------------------------------------------

resource "newrelic_alert_policy" "compound" {
  name                = "compound-alert-demo"
  incident_preference = "PER_POLICY"
}

# ---------------------------------------------------------------------------
# Two NRQL alert conditions, one per saturation signal. Filter by
# containerName (Constitution IV); query ContainerSample.
#
# The condition NAMES are exactly the signal identifiers the schema
# expects ("cpu_saturation", "memory_saturation"), so the notification
# template can emit them directly without a lookup table.
# ---------------------------------------------------------------------------

resource "newrelic_nrql_alert_condition" "cpu" {
  account_id = var.account_id
  policy_id  = newrelic_alert_policy.compound.id
  name       = "cpu_saturation"
  type       = "static"
  enabled    = true

  nrql {
    query = "FROM ContainerSample SELECT average(cpuPercent) WHERE containerName = '${var.target_container_name}'"
  }

  critical {
    operator              = "above"
    threshold             = var.cpu_threshold_percent
    threshold_duration    = var.evaluation_window_seconds
    threshold_occurrences = "ALL"
  }

  aggregation_method = "event_flow"
  aggregation_window = var.evaluation_window_seconds
  aggregation_delay  = 60
  fill_option        = "none"
}

resource "newrelic_nrql_alert_condition" "memory" {
  account_id = var.account_id
  policy_id  = newrelic_alert_policy.compound.id
  name       = "memory_saturation"
  type       = "static"
  enabled    = true

  nrql {
    query = "FROM ContainerSample SELECT average(memoryResidentSizeBytes) WHERE containerName = '${var.target_container_name}'"
  }

  critical {
    operator              = "above"
    threshold             = var.memory_threshold_bytes
    threshold_duration    = var.evaluation_window_seconds
    threshold_occurrences = "ALL"
  }

  aggregation_method = "event_flow"
  aggregation_window = var.evaluation_window_seconds
  aggregation_delay  = 60
  fill_option        = "none"
}

# ---------------------------------------------------------------------------
# Webhook destination + notification channel. The channel's payload template
# is the ONLY place that maps NR's incident shape into the schema in
# contracts/payload-schema.json. Schema changes require updates here in the
# same commit (Constitution IV).
# ---------------------------------------------------------------------------

resource "newrelic_notification_destination" "evaluator" {
  account_id = var.account_id
  name       = "compound-alert-evaluator"
  type       = "WEBHOOK"

  property {
    key   = "url"
    value = "${var.webhook_url}/webhook"
  }
}

resource "newrelic_notification_channel" "evaluator" {
  account_id     = var.account_id
  name           = "compound-alert-payload"
  type           = "WEBHOOK"
  destination_id = newrelic_notification_destination.evaluator.id
  product        = "IINT"

  property {
    key   = "headers"
    value = "{\"Content-Type\": \"application/json\"}"
  }

  property {
    key   = "payload"
    label = "Payload Template"
    value = <<-EOT
      {
        "container_name": "${var.target_container_name}",
        "incident_id": "{{ issueId }}",
        "signals": [{{#each accumulations.conditionName}}"{{ this }}"{{#unless @last}},{{/unless}}{{/each}}],
        "opened_at": "{{ createdAt }}"
      }
    EOT
  }
}

# ---------------------------------------------------------------------------
# Workflow that routes issues from the compound policy to the evaluator.
# ---------------------------------------------------------------------------

resource "newrelic_workflow" "compound" {
  account_id            = var.account_id
  name                  = "compound-alert-workflow"
  muting_rules_handling = "NOTIFY_ALL_ISSUES"
  enabled               = true

  issues_filter {
    name = "compound-policy-filter"
    type = "FILTER"

    predicate {
      attribute = "labels.policyIds"
      operator  = "EXACTLY_MATCHES"
      values    = [newrelic_alert_policy.compound.id]
    }
  }

  destination {
    channel_id = newrelic_notification_channel.evaluator.id
  }
}
