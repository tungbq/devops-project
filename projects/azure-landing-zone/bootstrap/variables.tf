variable "platform_subscription_id" {
  type = string
}

variable "workload_subscription_id" {
  description = "Subscription for the spokes. Leave empty to keep everything in one subscription"
  type        = string
  default     = null
}

variable "azure_devops_url" {
  description = "Your Azure DevOps organization, such as https://dev.azure.com/example"
  type        = string
}

variable "alert_email" {
  description = "Gets the budget warnings"
  type        = string
}

variable "approvers" {
  description = "Sign-in names of the people who may approve a change to Azure. They must be in the Azure DevOps organization"
  type        = list(string)

  validation {
    condition     = length(var.approvers) > 0
    error_message = "Name at least one approver, or nothing can ever be applied."
  }
}

variable "name" {
  description = "Short name used in every resource name"
  type        = string
  default     = "lz"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,5}$", var.name))
    error_message = "Use 2 to 6 lowercase letters or digits, starting with a letter."
  }
}

variable "location" {
  type    = string
  default = "southeastasia"
}

variable "teams" {
  description = "Each team gets a Microsoft Entra group, and may then get a spoke with the same name"
  type        = set(string)
  default     = ["app"]
}

variable "use_management_groups" {
  description = "Put the subscriptions into management groups and assign the policies there. Needs rights on the whole tenant"
  type        = bool
  default     = false
}

variable "allow_self_approval" {
  description = "Only for trying this alone: you may approve your own changes"
  type        = bool
  default     = false
}
