output "resource_group" {
  value = azurerm_resource_group.main.name
}

output "registry" {
  value = azurerm_container_registry.main.login_server
}

output "shop_url" {
  value = one([for app in azurerm_container_app.shop : "https://${app.ingress[0].fqdn}"])
}
