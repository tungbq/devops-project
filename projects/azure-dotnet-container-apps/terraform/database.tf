resource "azurerm_mssql_server" "main" {
  name                          = "sql-${local.suffix}-${random_string.unique.result}"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = var.database_move_ip != null
  tags                          = local.tags

  azuread_administrator {
    login_username              = var.database_admin_group.name
    object_id                   = var.database_admin_group.object_id
    azuread_authentication_only = true # no passwords to leak or rotate
  }
}

resource "azurerm_mssql_firewall_rule" "move" {
  count = var.database_move_ip == null ? 0 : 1

  name             = "database-move"
  server_id        = azurerm_mssql_server.main.id
  start_ip_address = var.database_move_ip
  end_ip_address   = var.database_move_ip
}

resource "azurerm_mssql_database" "main" {
  name           = var.name
  server_id      = azurerm_mssql_server.main.id
  collation      = var.database_collation
  zone_redundant = local.production
  tags           = local.tags

  # Staging pauses after an hour without the app, production never does
  sku_name                    = local.production ? "GP_Gen5_2" : "GP_S_Gen5_1"
  min_capacity                = local.production ? null : 0.5
  auto_pause_delay_in_minutes = local.production ? null : 60

  short_term_retention_policy {
    retention_days = local.production ? 14 : 7 # restore to any second in this window
  }

  dynamic "long_term_retention_policy" {
    for_each = local.production ? [1] : []
    content {
      weekly_retention  = "P5W"
      monthly_retention = "P12M"
    }
  }
}

# Records who signed in and what they ran
resource "azurerm_mssql_server_extended_auditing_policy" "main" {
  server_id              = azurerm_mssql_server.main.id
  log_monitoring_enabled = true
}

resource "azurerm_monitor_diagnostic_setting" "database_audit" {
  name                       = "audit"
  target_resource_id         = "${azurerm_mssql_server.main.id}/databases/master"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category = "SQLSecurityAuditEvents"
  }
}
