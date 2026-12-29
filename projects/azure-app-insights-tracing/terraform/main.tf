resource "azurerm_resource_group" "main" {
  name     = "rg-${var.name}-tracing"
  location = var.location
}

# One place for all services. Traces only connect when every service sends here
resource "azurerm_log_analytics_workspace" "main" {
  name                = "log-${var.name}-tracing"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  daily_quota_gb      = var.daily_cap_gb
  retention_in_days   = 30
}

resource "azurerm_application_insights" "main" {
  name                = "appi-${var.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  workspace_id        = azurerm_log_analytics_workspace.main.id
  application_type    = "web"
}
