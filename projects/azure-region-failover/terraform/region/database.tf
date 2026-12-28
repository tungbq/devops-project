resource "azurerm_postgresql_flexible_server" "main" {
  name                          = var.server_names.own
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "18"
  create_mode                   = var.copy_of == null ? "Default" : "Replica"
  source_server_id              = var.copy_of
  sku_name                      = var.database_size
  storage_mb                    = 32768
  auto_grow_enabled             = true
  public_network_access_enabled = false
  tags                          = var.tags

  authentication {
    active_directory_auth_enabled = true
    password_auth_enabled         = false # no passwords to leak or rotate
    tenant_id                     = var.tenant_id
  }

  lifecycle {
    prevent_destroy = true
    # After a switch the roles are swapped, and the disk grows by itself. Terraform must not undo that
    ignore_changes = [create_mode, source_server_id, storage_mb, zone]
  }
}

# Gives the database an address inside the network, its only door
resource "azurerm_private_endpoint" "database" {
  name                = "pe-${local.suffix}-database"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = azurerm_subnet.database.id
  tags                = var.tags

  private_service_connection {
    name                           = "database"
    private_connection_resource_id = azurerm_postgresql_flexible_server.main.id
    subresource_names              = ["postgresqlServer"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "database"
    private_dns_zone_ids = [var.private_dns_zone_id]
  }
}
