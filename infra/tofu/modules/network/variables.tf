variable "name" {
  description = "Workload/environment suffix used in resource names, e.g. platform-dev-weu."
  type        = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "address_space" {
  description = "VNet CIDR, e.g. 10.40.0.0/16."
  type        = string

  validation {
    condition     = can(cidrhost(var.address_space, 0))
    error_message = "address_space must be a valid CIDR."
  }
}

variable "subnets" {
  description = "Map of subnet name => settings."
  type = map(object({
    cidr              = string
    private_endpoints = optional(bool, false)
  }))
}

variable "tags" {
  type    = map(string)
  default = {}
}
