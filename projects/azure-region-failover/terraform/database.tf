# One name for writing that follows the promotion, so the app needs no new settings
resource "azurerm_postgresql_flexible_server_virtual_endpoint" "main" {
  name              = local.writer_endpoint
  source_server_id  = module.region_a.server_id
  replica_server_id = module.region_b.server_id
  type              = "ReadWrite"
}

# Users and data are copied to region b by PostgreSQL itself
resource "azurerm_postgresql_flexible_server_active_directory_administrator" "main" {
  server_name         = module.region_a.server_name
  resource_group_name = module.region_a.resource_group_name
  tenant_id           = var.database_admin_group.tenant_id
  object_id           = var.database_admin_group.object_id
  principal_name      = var.database_admin_group.name
  principal_type      = "Group"
}

resource "azurerm_postgresql_flexible_server_database" "main" {
  name      = "orders"
  server_id = module.region_a.server_id

  lifecycle {
    prevent_destroy = true
  }
}

# Makes the servers' normal names point to their private addresses, in both networks
resource "azurerm_private_dns_zone" "database" {
  name                = "privatelink.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.global.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "database" {
  for_each = { a = module.region_a.network_id, b = module.region_b.network_id }

  name                = "region-${each.key}"
  private_dns_zone_id = azurerm_private_dns_zone.database.id
  virtual_network_id  = each.value
  tags                = local.tags
}

# The two networks can reach each other: the app writes across regions after a switch
resource "azurerm_virtual_network_peering" "a_to_b" {
  name                      = "to-region-b"
  resource_group_name       = module.region_a.resource_group_name
  virtual_network_name      = module.region_a.network_name
  remote_virtual_network_id = module.region_b.network_id
}

resource "azurerm_virtual_network_peering" "b_to_a" {
  name                      = "to-region-a"
  resource_group_name       = module.region_b.resource_group_name
  virtual_network_name      = module.region_b.network_name
  remote_virtual_network_id = module.region_a.network_id
}
