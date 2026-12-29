resource "azurerm_resource_group" "main" {
  name     = "rg-${var.name}-sentinel"
  location = var.location
}

resource "azurerm_log_analytics_workspace" "main" {
  name                         = "log-${var.name}-sentinel"
  resource_group_name          = azurerm_resource_group.main.name
  location                     = azurerm_resource_group.main.location
  sku                          = "PerGB2018"
  daily_quota_gb               = var.daily_cap_gb
  retention_in_days            = 90 # included in the price of Sentinel
  local_authentication_enabled = false
}

resource "azurerm_sentinel_log_analytics_workspace_onboarding" "main" {
  workspace_id = azurerm_log_analytics_workspace.main.id
}
