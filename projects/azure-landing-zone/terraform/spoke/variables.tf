variable "name" {
  type = string
}

variable "key_vault_name" {
  type = string
}

variable "location" {
  type = string
}

variable "address_space" {
  type = string
}

variable "purge_protection" {
  type = bool
}

variable "team_group_id" {
  type = string
}

variable "firewall_private_ip" {
  type = string
}

variable "log_workspace_id" {
  type = string
}

variable "key_vault_dns_zone" {
  description = "ID of the private DNS zone in the hub"
  type        = string
}

variable "hub" {
  type = object({ network_id = string, network_name = string, resource_group = string, address_space = string })
}

variable "tags" {
  type = map(string)
}
