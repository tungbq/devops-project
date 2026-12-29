resource "azurerm_postgresql_flexible_server" "main" {
  name                          = "psql-${local.suffix}-${random_string.unique.result}"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "18"
  sku_name                      = local.production ? "GP_Standard_D2ds_v5" : "B_Standard_B1ms"
  backup_retention_days         = local.production ? 35 : 7 # restore to any second in this window
  public_network_access_enabled = false
  delegated_subnet_id           = azurerm_subnet.main["database"].id
  private_dns_zone_id           = azurerm_private_dns_zone.database.id
  tags                          = local.tags

  authentication {
    active_directory_auth_enabled = true
    password_auth_enabled         = false
    tenant_id                     = data.azurerm_client_config.current.tenant_id
  }

  dynamic "high_availability" {
    for_each = local.production ? [1] : []
    content {
      mode = "ZoneRedundant"
    }
  }

  lifecycle {
    ignore_changes = [zone, high_availability[0].standby_availability_zone] # Azure picks these, and swaps them in a failover
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.database]
}

resource "azurerm_postgresql_flexible_server_database" "orders" {
  name      = "orders"
  server_id = azurerm_postgresql_flexible_server.main.id
}

# Creates the tables and the database users of the shop and the worker
resource "azurerm_postgresql_flexible_server_active_directory_administrator" "operator" {
  server_name         = azurerm_postgresql_flexible_server.main.name
  resource_group_name = azurerm_resource_group.main.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  object_id           = azurerm_user_assigned_identity.main["operator"].principal_id
  principal_name      = azurerm_user_assigned_identity.main["operator"].name
  principal_type      = "ServicePrincipal"
}
