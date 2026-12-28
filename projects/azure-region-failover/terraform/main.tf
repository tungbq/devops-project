locals {
  tags = {
    Project   = var.name
    ManagedBy = "terraform"
  }
  servers         = "pg-${var.name}-${random_string.unique.result}" # plus -a or -b
  writer_endpoint = "${local.servers}-main"
}

# Database and Front Door names are shared by all Azure customers
resource "random_string" "unique" {
  length  = 6
  special = false
  upper   = false
}

module "region_a" {
  source = "./region"

  key                 = "a"
  name                = var.name
  location            = var.locations.a
  address_space       = "10.40.0.0/16"
  container_image     = var.container_image
  database_size       = var.database_size
  server_names        = { own = "${local.servers}-a", other = "${local.servers}-b" }
  write_host          = "${local.writer_endpoint}.writer.postgres.database.azure.com"
  private_dns_zone_id = azurerm_private_dns_zone.database.id
  tenant_id           = var.database_admin_group.tenant_id
  tags                = local.tags
}

module "region_b" {
  source = "./region"

  key                 = "b"
  name                = var.name
  location            = var.locations.b
  address_space       = "10.41.0.0/16"
  container_image     = var.container_image
  database_size       = var.database_size
  copy_of             = module.region_a.server_id
  server_names        = { own = "${local.servers}-b", other = "${local.servers}-a" }
  write_host          = "${local.writer_endpoint}.writer.postgres.database.azure.com"
  private_dns_zone_id = azurerm_private_dns_zone.database.id
  tenant_id           = var.database_admin_group.tenant_id
  tags                = local.tags

  # The copy starts with the administrator and the database in it
  depends_on = [
    azurerm_postgresql_flexible_server_active_directory_administrator.main,
    azurerm_postgresql_flexible_server_database.main,
  ]
}

# What both regions share. Its group sits in region b: a group in a failed region may refuse changes,
# and Front Door must be changed when region a fails
resource "azurerm_resource_group" "global" {
  name     = "rg-${var.name}-global"
  location = var.locations.b
  tags     = local.tags
}
