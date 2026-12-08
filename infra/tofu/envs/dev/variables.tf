variable "subscription_id" {
  type = string
}

variable "environment" {
  type = string
  validation {
    condition     = contains(["dev", "uat", "prod"], var.environment)
    error_message = "environment must be dev, uat or prod."
  }
}

variable "location" {
  type    = string
  default = "westeurope"
}

variable "location_short" {
  type    = string
  default = "weu"
}

variable "address_space" {
  type = string
}

variable "aks_admin_group_object_ids" {
  type = list(string)
}

variable "api_authorized_ip_ranges" {
  type = list(string)
}

variable "github_owner" {
  type = string
}

variable "alert_email" {
  type = string
}

variable "monthly_budget" {
  description = "Monthly budget in subscription currency; forecasted 80% triggers an alert."
  type        = number
  default     = 300
}

variable "cost_center" {
  type    = string
  default = "platform"
}

variable "state_passphrase" {
  description = "State encryption passphrase - injected from OpenBao/Key Vault via TF_VAR_state_passphrase."
  type        = string
  sensitive   = true
}
