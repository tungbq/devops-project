# Written by bootstrap into settings.auto.tfvars.json

variable "name" {
  description = "Short name used in every resource name"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,5}$", var.name))
    error_message = "Use 2 to 6 lowercase letters or digits, starting with a letter."
  }
}

variable "location" {
  type = string
}

variable "platform_subscription_id" {
  type = string
}

variable "workload_subscription_id" {
  description = "Subscription for the spokes. Leave empty to keep everything in one subscription"
  type        = string
  default     = null
}

variable "management_group_id" {
  description = "Where the policies are assigned. Leave empty to assign them to the subscriptions"
  type        = string
  default     = null
}

variable "state_resource_group_id" {
  description = "Resource group with the Terraform state, the one exception from the storage policy"
  type        = string
}

variable "group_ids" {
  description = "Microsoft Entra groups that get access. One team per spoke"
  type        = object({ platform = string, security = string, teams = map(string) })
}

variable "pipeline_principal_ids" {
  description = "The two pipeline identities. Only used by verify.sh, which checks their rights"
  type        = object({ plan = string, apply = string })
}

variable "alert_email" {
  type = string
}

# Yours to change

variable "allowed_locations" {
  description = "Regions where resources may be created. The region of the landing zone is always allowed"
  type        = list(string)
  default     = []
}

variable "hub_address_space" {
  type    = string
  default = "10.10.0.0/22"
}

variable "spokes" {
  description = "One network, key vault and identity per team. The key must be a team in bootstrap"
  type = map(object({
    address_space    = string
    purge_protection = optional(bool, false) # cannot be switched off again, so off for a trial
  }))
  default = {
    app = { address_space = "10.10.4.0/22" }
  }

  validation {
    condition     = alltrue([for name in keys(var.spokes) : can(regex("^[a-z][a-z0-9]{1,7}$", name))])
    error_message = "Spoke names need 2 to 8 lowercase letters or digits, starting with a letter."
  }
  validation {
    condition     = alltrue([for name in keys(var.spokes) : contains(keys(var.group_ids.teams), name)])
    error_message = "Every spoke needs a team with the same name. Add it to teams in bootstrap first."
  }
  # Blocks of one size can only overlap when they are equal
  validation {
    condition = alltrue([for s in var.spokes : can(regex("/22$", s.address_space)) && cidrsubnet(s.address_space, 0, 0) == s.address_space]) && (
      length(distinct(concat([var.hub_address_space], [for s in var.spokes : s.address_space]))) == length(var.spokes) + 1
    )
    error_message = "Every spoke needs its own /22 block, different from the hub."
  }
}

variable "firewall_private_ip" {
  description = "Address of a firewall in the hub. Empty means that spokes have no way to the internet at all"
  type        = string
  default     = null
}

variable "monthly_budget" {
  description = "Per subscription, in its billing currency. Azure sends an email, it does not stop anything"
  type        = number
  default     = 15
}

variable "daily_log_limit_gb" {
  description = "Logs above this are dropped until the next day. The default stays inside the free 5 GB a month"
  type        = number
  default     = 0.16
}
