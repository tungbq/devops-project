data "azurerm_client_config" "current" {}

locals {
  production = var.environment == "production"
  suffix     = "${var.name}-${var.environment}"
  tags = {
    Project     = var.name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# Registry, database and Service Bus names are shared by all Azure customers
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

# One identity for each job, so that each one gets only the rights it needs
resource "azurerm_user_assigned_identity" "main" {
  for_each = toset(["shop", "worker", "scaler", "operator"])

  name                = "id-${local.suffix}-${each.key}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "pull_images" {
  for_each = toset(["shop", "worker", "operator"])

  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.main[each.key].principal_id
}
