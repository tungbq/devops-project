variable "subscription_id" {
  description = "Subscription to watch. Sentinel is created here too"
  type        = string
}

variable "name" {
  description = "Short name used in every resource name"
  type        = string
  default     = "security"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,11}$", var.name))
    error_message = "Use 2 to 12 lowercase letters or digits, starting with a letter."
  }
}

variable "location" {
  type    = string
  default = "southeastasia"
}

variable "key_vault_ids" {
  description = "Resource IDs of the key vaults to watch"
  type        = set(string)
}

variable "daily_cap_gb" {
  description = "Collection stops for the rest of the day at this amount. Set it well above a normal day, because the rules see nothing after that"
  type        = number
  default     = 5

  validation {
    condition     = var.daily_cap_gb > 0
    error_message = "Set a limit above 0, so a flood of logs cannot create an unlimited bill."
  }
}

variable "alert_email" {
  type = string
}
