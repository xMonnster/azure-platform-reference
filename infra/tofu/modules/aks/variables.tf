variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "kubernetes_version" {
  description = "Minor version; patch upgrades are automatic."
  type        = string
  default     = "1.33"
}

variable "sku_tier" {
  description = "Free for dev, Standard (uptime SLA) for prod."
  type        = string
  default     = "Free"
  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be Free, Standard or Premium."
  }
}

variable "admin_group_object_ids" {
  description = "Entra ID groups with cluster-admin."
  type        = list(string)
}

variable "zones" {
  type    = list(string)
  default = ["1", "2", "3"]
}

variable "system_vm_size" {
  type    = string
  default = "Standard_D2ads_v5"
}

variable "user_vm_size" {
  type    = string
  default = "Standard_D4ads_v5"
}

variable "user_pool_min" {
  type    = number
  default = 1
}

variable "user_pool_max" {
  type    = number
  default = 5
}

variable "user_pool_spot" {
  description = "Use Spot VMs for the user pool (dev only - nodes can be evicted)."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "log_daily_quota_gb" {
  type    = number
  default = 5
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "api_authorized_ip_ranges" {
  description = "CIDRs allowed to reach the Kubernetes API server."
  type        = list(string)

  validation {
    condition     = length(var.api_authorized_ip_ranges) > 0 && !contains(var.api_authorized_ip_ranges, "0.0.0.0/0")
    error_message = "API server must not be open to the whole internet."
  }
}
