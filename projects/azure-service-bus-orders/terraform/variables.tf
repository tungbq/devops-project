variable "subscription_id" {
  type = string
}

variable "name" {
  description = "Short name used in every resource name"
  type        = string
  default     = "shop"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,10}$", var.name))
    error_message = "Use 2 to 11 lowercase letters or digits, starting with a letter."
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
  description = "Image to run. Leave empty on the first apply, which creates the registry to push it to"
  type        = string
  default     = null
}

variable "invoice_url" {
  description = "Address of the invoice system that the workers call"
  type        = string

  validation {
    condition     = startswith(var.invoice_url, "https://")
    error_message = "Orders contain customer data, so the address must start with https://."
  }
}

variable "max_workers" {
  description = "Most workers at the same time. This also limits how many calls the invoice system gets at once"
  type        = number
  default     = 10
}

variable "alert_email" {
  type = string
}
