output "site" {
  value = "https://${azurerm_cdn_frontdoor_endpoint.main.host_name}"
}

output "app_identities" {
  description = "Database users to create for the app"
  value       = [module.region_a.identity_name, module.region_b.identity_name]
}

output "failover_settings" {
  description = "Save as failover.env for failover.sh"
  value       = <<-EOT
    SITE=https://${azurerm_cdn_frontdoor_endpoint.main.host_name}
    SERVERS=${local.servers}
    RESOURCE_GROUPS=rg-${var.name}
    FRONT_DOOR=${azurerm_cdn_frontdoor_profile.main.name}
  EOT
}
