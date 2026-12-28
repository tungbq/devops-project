variable "subscription_id" {
  type = string
}

variable "name" {
  description = "Short name used in every resource name"
  type        = string
  default     = "orders"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,11}$", var.name))
    error_message = "Use 2 to 12 lowercase letters or digits, starting with a letter."
  }
}

variable "locations" {
  description = "Region a normally accepts the writes, region b holds the copy. Pick a pair: https://learn.microsoft.com/azure/reliability/regions-paired"
  type        = object({ a = string, b = string })
  default     = { a = "northeurope", b = "westeurope" }

  validation {
    condition     = replace(lower(var.locations.a), " ", "") != replace(lower(var.locations.b), " ", "")
    error_message = "Use two different regions. A copy in the same region fails together with the original."
  }
}

variable "container_image" {
  description = "Image in a registry that works without region a, such as ghcr.io/you/orders:1"
  type        = string
}

variable "database_size" {
  description = "Same size in both regions, otherwise Azure refuses to swap them. The cheap Burstable sizes cannot have a copy"
  type        = string
  default     = "GP_Standard_D2ds_v5"

  validation {
    condition     = !startswith(var.database_size, "B_")
    error_message = "Burstable sizes do not support read replicas."
  }
}

variable "database_admin_group" {
  description = "Microsoft Entra group that administers the database. There is no password login"
  type        = object({ name = string, object_id = string, tenant_id = string })
}

variable "alert_email" {
  type = string
}
