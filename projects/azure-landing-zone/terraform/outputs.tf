output "expected" {
  description = "What verify.sh compares with the real Azure"
  value = {
    name               = var.name
    location           = var.location
    platform           = var.platform_subscription_id
    workload           = local.workload_subscription_id
    policies           = sort(keys(local.policies))
    pipeline           = var.pipeline_principal_ids
    hub_group          = azurerm_resource_group.hub.name
    key_vault_dns_zone = azurerm_private_dns_zone.key_vault.name
    spokes             = { for name, spoke in module.spoke : name => spoke.expected }
    firewall_in_use    = var.firewall_private_ip != null
  }
}
