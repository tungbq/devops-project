data "azurerm_client_config" "current" {}

# What the team works in
resource "azurerm_resource_group" "team" {
  name     = "rg-${var.name}"
  location = var.location
  tags     = var.tags
}

resource "azurerm_key_vault" "main" {
  name                          = var.key_vault_name
  resource_group_name           = azurerm_resource_group.team.name
  location                      = var.location
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true # the same role system as everything else, no separate access list
  public_network_access_enabled = false
  soft_delete_retention_days    = 7
  purge_protection_enabled      = var.purge_protection
  tags                          = var.tags

  network_acls {
    default_action = "Deny"
    bypass         = "None"
  }
}

# Gives the vault an address inside the network, and writes it into the DNS zone
resource "azurerm_private_endpoint" "key_vault" {
  name                = "pe-${var.name}-vault"
  resource_group_name = azurerm_resource_group.network.name
  location            = var.location
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "vault"
    private_connection_resource_id = azurerm_key_vault.main.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "vault"
    private_dns_zone_ids = [var.key_vault_dns_zone]
  }
}

resource "azurerm_private_dns_zone_virtual_network_link" "key_vault" {
  provider = azurerm.hub

  name                = var.name
  private_dns_zone_id = var.key_vault_dns_zone
  virtual_network_id  = azurerm_virtual_network.main.id
  tags                = var.tags
}

# Who read which secret
resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  name                       = "audit"
  target_resource_id         = azurerm_key_vault.main.id
  log_analytics_workspace_id = var.log_workspace_id

  enabled_log {
    category_group = "audit"
  }
}
