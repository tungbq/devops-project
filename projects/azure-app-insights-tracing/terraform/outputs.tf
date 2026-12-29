output "connection_string" {
  description = "Set it as APPLICATIONINSIGHTS_CONNECTION_STRING in every service"
  value       = azurerm_application_insights.main.connection_string
  sensitive   = true
}
