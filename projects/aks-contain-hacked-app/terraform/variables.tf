variable "subscription_id" {
  type = string
}

variable "name" {
  description = "Short name used in every resource name"
  type        = string
  default     = "shop"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,9}$", var.name))
    error_message = "Use 2 to 10 lowercase letters or digits, starting with a letter."
  }
}

variable "location" {
  type    = string
  default = "westeurope"
}

variable "admin_group_id" {
  description = "Object ID of the Microsoft Entra group that administers the cluster and the vault"
  type        = string
}

variable "admin_ip_ranges" {
  description = "Public addresses of your office, VPN or build servers. Only these reach the Kubernetes API and the vault"
  type        = list(string)

  validation {
    condition     = length(var.admin_ip_ranges) > 0 && alltrue([for r in var.admin_ip_ranges : can(cidrhost(r, 0)) && !endswith(r, "/0")])
    error_message = "Give at least one range such as 203.0.113.0/24. A range that ends with /0 would open the cluster to everyone."
  }
}
