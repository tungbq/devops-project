# The rules name address ranges on purpose. The tag "VirtualNetwork" also covers every range in a route
# table, and ours holds 0.0.0.0/0, so that tag would allow the whole internet.
locals {
  workload  = azurerm_subnet.workload.address_prefixes[0]
  endpoints = azurerm_subnet.private_endpoints.address_prefixes[0]
  # A firewall in the hub decides about the internet, so these rules must let that traffic reach it
  way_out = var.firewall_private_ip == null ? [var.address_space, var.hub.address_space] : ["0.0.0.0/0"]

  rules = {
    workload = {
      https-from-hub = { priority = 100, direction = "Inbound", access = "Allow", port = "443", from = [var.hub.address_space], to = [local.workload] }
      nothing-else   = { priority = 4096, direction = "Inbound", access = "Deny", port = "*", from = ["*"], to = ["*"] }
      way-out        = { priority = 100, direction = "Outbound", access = "Allow", port = "*", from = [local.workload], to = local.way_out }
      no-other-way   = { priority = 4096, direction = "Outbound", access = "Deny", port = "*", from = ["*"], to = ["*"] }
    }
    private_endpoints = {
      https-from-spoke-and-hub = { priority = 100, direction = "Inbound", access = "Allow", port = "443", from = [local.workload, var.hub.address_space], to = [local.endpoints] }
      nothing-else             = { priority = 4096, direction = "Inbound", access = "Deny", port = "*", from = ["*"], to = ["*"] }
    }
  }
}

resource "azurerm_network_security_group" "main" {
  for_each = local.rules

  name                = "nsg-${var.name}-${replace(each.key, "_", "-")}"
  resource_group_name = azurerm_resource_group.network.name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_network_security_rule" "main" {
  for_each = merge([for group, rules in local.rules : { for name, rule in rules : "${group}/${name}" => merge(rule, { group = group, name = name }) }]...)

  name                         = each.value.name
  resource_group_name          = azurerm_resource_group.network.name
  network_security_group_name  = azurerm_network_security_group.main[each.value.group].name
  priority                     = each.value.priority
  direction                    = each.value.direction
  access                       = each.value.access
  protocol                     = each.value.port == "443" ? "Tcp" : "*"
  source_port_range            = "*"
  destination_port_range       = each.value.port
  source_address_prefix        = contains(each.value.from, "*") ? "*" : null
  source_address_prefixes      = contains(each.value.from, "*") ? null : each.value.from
  destination_address_prefix   = contains(each.value.to, "*") ? "*" : null
  destination_address_prefixes = contains(each.value.to, "*") ? null : each.value.to
}

resource "azurerm_subnet_network_security_group_association" "main" {
  for_each = { workload = azurerm_subnet.workload.id, private_endpoints = azurerm_subnet.private_endpoints.id }

  subnet_id                 = each.value
  network_security_group_id = azurerm_network_security_group.main[each.key].id
}
