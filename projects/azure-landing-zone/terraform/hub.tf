resource "azurerm_virtual_network" "hub" {
  name                = "vnet-${var.name}-hub"
  resource_group_name = azurerm_resource_group.hub.name
  location            = var.location
  address_space       = [var.hub_address_space]
  tags                = local.tags
}

# For what serves all spokes later: private build agents, a jump host, a DNS resolver
resource "azurerm_subnet" "management" {
  name                            = "management"
  resource_group_name             = azurerm_resource_group.hub.name
  virtual_network_name            = azurerm_virtual_network.hub.name
  address_prefixes                = [cidrsubnet(var.hub_address_space, 2, 0)]
  default_outbound_access_enabled = false
}

resource "azurerm_network_security_group" "management" {
  name                = "nsg-${var.name}-hub-management"
  resource_group_name = azurerm_resource_group.hub.name
  location            = var.location
  tags                = local.tags
}

resource "azurerm_network_security_rule" "management_nothing_in" {
  name                        = "nothing-in"
  resource_group_name         = azurerm_resource_group.hub.name
  network_security_group_name = azurerm_network_security_group.management.name
  priority                    = 4096
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "*"
  destination_address_prefix  = "*"
}

resource "azurerm_subnet_network_security_group_association" "management" {
  subnet_id                 = azurerm_subnet.management.id
  network_security_group_id = azurerm_network_security_group.management.id
}

# Makes the normal name of a vault point to its private address.
# One zone per service, kept in the hub and linked to every network
resource "azurerm_private_dns_zone" "key_vault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = azurerm_resource_group.hub.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "hub" {
  name                = "hub"
  private_dns_zone_id = azurerm_private_dns_zone.key_vault.id
  virtual_network_id  = azurerm_virtual_network.hub.id
  tags                = local.tags
}
