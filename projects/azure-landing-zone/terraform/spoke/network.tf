# The team manages its own group, but not the network it lives in
resource "azurerm_resource_group" "network" {
  name     = "rg-${var.name}-network"
  location = var.location
  tags     = var.tags
}

resource "azurerm_virtual_network" "main" {
  name                = "vnet-${var.name}"
  resource_group_name = azurerm_resource_group.network.name
  location            = var.location
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "workload" {
  name                            = "workload"
  resource_group_name             = azurerm_resource_group.network.name
  virtual_network_name            = azurerm_virtual_network.main.name
  address_prefixes                = [cidrsubnet(var.address_space, 2, 0)]
  default_outbound_access_enabled = false # Azure would otherwise give machines a hidden way out
}

resource "azurerm_subnet" "private_endpoints" {
  name                              = "private-endpoints"
  resource_group_name               = azurerm_resource_group.network.name
  virtual_network_name              = azurerm_virtual_network.main.name
  address_prefixes                  = [cidrsubnet(var.address_space, 5, 8)]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = "Enabled" # without this, network rules do not apply to private endpoints
}

# Both directions are needed. Spokes do not see each other, only the hub
resource "azurerm_virtual_network_peering" "to_hub" {
  name                      = "to-hub"
  resource_group_name       = azurerm_resource_group.network.name
  virtual_network_name      = azurerm_virtual_network.main.name
  remote_virtual_network_id = var.hub.network_id
  allow_forwarded_traffic   = var.firewall_private_ip != null
}

resource "azurerm_virtual_network_peering" "from_hub" {
  provider = azurerm.hub

  name                      = "to-${var.name}"
  resource_group_name       = var.hub.resource_group
  virtual_network_name      = var.hub.network_name
  remote_virtual_network_id = azurerm_virtual_network.main.id
  allow_forwarded_traffic   = var.firewall_private_ip != null
}

resource "azurerm_route_table" "main" {
  name                          = "rt-${var.name}"
  resource_group_name           = azurerm_resource_group.network.name
  location                      = var.location
  bgp_route_propagation_enabled = false # a gateway in the hub must not add a way around this
  tags                          = var.tags
}

resource "azurerm_route" "internet" {
  name                   = "internet"
  resource_group_name    = azurerm_resource_group.network.name
  route_table_name       = azurerm_route_table.main.name
  address_prefix         = "0.0.0.0/0"
  next_hop_type          = var.firewall_private_ip == null ? "None" : "VirtualAppliance"
  next_hop_in_ip_address = var.firewall_private_ip
}

resource "azurerm_subnet_route_table_association" "main" {
  for_each = { workload = azurerm_subnet.workload.id, private_endpoints = azurerm_subnet.private_endpoints.id }

  subnet_id      = each.value
  route_table_id = azurerm_route_table.main.id
}
