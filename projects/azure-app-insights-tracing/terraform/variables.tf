variable "subscription_id" {
  type = string
}

variable "name" {
  description = "Short name used in every resource name"
  type        = string
  default     = "shop"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,11}$", var.name))
    error_message = "Use 2 to 12 lowercase letters or digits, starting with a letter."
  }
}

variable "location" {
  type    = string
  default = "southeastasia"
}

variable "entry_service" {
  description = "OTEL_SERVICE_NAME of the service where customers arrive"
  type        = string
  default     = "shop"

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]+$", var.entry_service))
    error_message = "Use only letters, digits, dots, dashes and underscores."
  }
}

variable "slow_after_ms" {
  description = "An order that takes longer than this counts as a problem"
  type        = number
  default     = 1000
}

variable "orders_before_alert" {
  description = "Send an email when one cause hits more orders than this within five minutes"
  type        = number
  default     = 5
}

variable "daily_cap_gb" {
  description = "Collection stops for the rest of the day at this amount. Set it well above a normal day"
  type        = number
  default     = 1

  validation {
    condition     = var.daily_cap_gb > 0
    error_message = "Set a limit above 0, so that a flood of errors cannot create an unlimited bill."
  }
}

variable "alert_email" {
  type = string
}
