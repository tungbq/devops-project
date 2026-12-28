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

variable "environment" {
  type    = string
  default = "staging"

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}

variable "location" {
  type    = string
  default = "southeastasia"
}

variable "container_image" {
  description = "First image to run. Leave empty on the first apply, which creates the registry to push it to"
  type        = string
  default     = null
}

variable "max_replicas" {
  type    = number
  default = 10
}

variable "database_admin_group" {
  description = "Microsoft Entra group that administers the database. There is no password login"
  type        = object({ name = string, object_id = string })
}

variable "database_collation" {
  description = "Sorting and comparison rules. Must match the old server"
  type        = string
  default     = "SQL_Latin1_General_CP1_CI_AS"
}

variable "database_move_ip" {
  description = "Public address the database is copied from. Set it for the move, then remove it to close the door"
  type        = string
  default     = null

  validation {
    condition     = var.database_move_ip == null || (can(cidrhost("${var.database_move_ip}/32", 0)) && var.database_move_ip != "0.0.0.0")
    error_message = "Use one IPv4 address. 0.0.0.0 would open the database to every Azure customer."
  }
}

variable "alert_email" {
  type = string
}
