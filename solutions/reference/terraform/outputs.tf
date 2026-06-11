output "policy_id" {
  description = "Compound alert policy ID. Used by verify.sh phase-b."
  value       = newrelic_alert_policy.compound.id
}

output "destination_id" {
  description = "Webhook destination ID."
  value       = newrelic_notification_destination.evaluator.id
}

output "destination_url" {
  description = "Resolved webhook URL the destination will POST to."
  value       = "${var.webhook_url}/webhook"
}

output "workflow_id" {
  description = "Workflow that routes issues to the evaluator."
  value       = newrelic_workflow.compound.id
}

output "cpu_condition_id" {
  description = "CPU saturation NRQL condition ID."
  value       = newrelic_nrql_alert_condition.cpu.id
}

output "memory_condition_id" {
  description = "Memory saturation NRQL condition ID."
  value       = newrelic_nrql_alert_condition.memory.id
}
