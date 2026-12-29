output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "location" {
  value = azurerm_resource_group.main.location
}

output "network_id" {
  value = azurerm_virtual_network.main.id
}

output "network_name" {
  value = azurerm_virtual_network.main.name
}

output "server_id" {
  value = azurerm_postgresql_flexible_server.main.id

  depends_on = [azurerm_private_endpoint.database] # Azure changes one thing at a time on a server
}

output "copy_of" {
  value = azurerm_postgresql_flexible_server.main.source_server_id
}

output "server_name" {
  value = azurerm_postgresql_flexible_server.main.name
}

output "identity_name" {
  value = azurerm_user_assigned_identity.app.name
}

output "environment_id" {
  value = azurerm_container_app_environment.main.id
}

output "app_host" {
  value = azurerm_container_app.main.ingress[0].fqdn
}
