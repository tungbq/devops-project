output "resource_group" {
  value = azurerm_resource_group.main.name
}

output "registry" {
  value = azurerm_container_registry.main.login_server
}

output "database_server" {
  value = azurerm_mssql_server.main.fully_qualified_domain_name
}

output "app_identity" {
  description = "Database user to create for the app, see database/app-access.sql"
  value       = azurerm_user_assigned_identity.app.name
}

output "app_url" {
  value = one([for app in azurerm_container_app.main : "https://${app.ingress[0].fqdn}"])
}
