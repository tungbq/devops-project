locals {
  production = var.environment == "production"
  suffix     = "${var.name}-${var.environment}"
  tags = {
    Project     = var.name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# Registry and database server names are shared by all Azure customers
resource "random_string" "unique" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "main" {
  name     = "rg-${local.suffix}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_container_registry" "main" {
  name                = "cr${var.name}${var.environment}${random_string.unique.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Standard"
  admin_enabled       = false # sign in with an identity, not a shared password
  tags                = local.tags
}

# One identity for the app: it pulls the image and signs in to the database
resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "app_pulls_images" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
}

# Stops anyone, including Terraform, from deleting production by accident
resource "azurerm_management_lock" "production" {
  count = local.production ? 1 : 0

  name       = "no-delete"
  scope      = azurerm_mssql_database.main.id
  lock_level = "CanNotDelete"
}
