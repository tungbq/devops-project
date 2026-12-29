# Sign-ins and changes to users and apps (tables SigninLogs and AuditLogs)
resource "azurerm_monitor_aad_diagnostic_setting" "entra" {
  name                       = "to-sentinel"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "SignInLogs"
  }
  enabled_log {
    category = "AuditLogs"
  }
}

# Changes to Azure resources, roles and logging (table AzureActivity)
resource "azurerm_monitor_diagnostic_setting" "subscription" {
  name                       = "to-sentinel"
  target_resource_id         = "/subscriptions/${var.subscription_id}"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "Administrative"
  }
}

# Every use of a secret (table AZKVAuditLogs)
resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  for_each = { for id in var.key_vault_ids : basename(id) => id }

  name                           = "to-sentinel"
  target_resource_id             = each.value
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.main.id
  log_analytics_destination_type = "Dedicated" # the other choice, AzureDiagnostics, fills a table the rules do not read

  enabled_log {
    category = "AuditEvent"
  }
}
