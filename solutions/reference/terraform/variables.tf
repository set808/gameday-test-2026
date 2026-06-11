variable "account_id" {
  description = "New Relic account ID where alerts and the workflow will be created."
  type        = number
}

variable "user_api_key" {
  description = "New Relic User API key (admin scope). MUST be distinct from the ingest license key."
  type        = string
  sensitive   = true
}

variable "region" {
  description = "New Relic region: US or EU."
  type        = string
  default     = "US"
}

variable "target_container_name" {
  description = "Stable containerName label on the target. Must match the value the infra agent reports for the stress-ng container."
  type        = string
  default     = "compound-alert-target"
}

variable "webhook_url" {
  description = "Public URL of the local evaluator (paste the value from var/webhook_url.txt). The /webhook path is appended automatically."
  type        = string
}

variable "cpu_threshold_percent" {
  description = "Static threshold above which cpuPercent on the target is considered saturating, in percent."
  type        = number
  default     = 80
}

variable "memory_threshold_bytes" {
  description = "Static threshold above which memoryResidentSizeBytes on the target is considered saturating."
  type        = number
  default     = 300000000
}

variable "evaluation_window_seconds" {
  description = "Window over which the saturation NRQL is averaged."
  type        = number
  default     = 60
}
