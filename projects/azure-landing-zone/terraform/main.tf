locals {
  workload_subscription_id = coalesce(var.workload_subscription_id, var.platform_subscription_id)
  subscription_ids         = toset([var.platform_subscription_id, local.workload_subscription_id])

  tags = {
    Project     = var.name
    Environment = "landing-zone"
    ManagedBy   = "terraform"
  }
}

# Key vault names are shared by all Azure customers
resource "random_string" "unique" {
  length  = 5
  special = false
  upper   = false
}

resource "azurerm_resource_group" "hub" {
  name     = "rg-${var.name}-hub"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "logs" {
  name     = "rg-${var.name}-logs"
  location = var.location
  tags     = local.tags
}

module "spoke" {
  source   = "./spoke"
  for_each = var.spokes

  providers = {
    azurerm     = azurerm.workload
    azurerm.hub = azurerm
  }

  name                = "${var.name}-${each.key}"
  key_vault_name      = "kv-${var.name}-${each.key}-${random_string.unique.result}"
  location            = var.location
  address_space       = each.value.address_space
  purge_protection    = each.value.purge_protection
  team_group_id       = var.group_ids.teams[each.key]
  firewall_private_ip = var.firewall_private_ip
  log_workspace_id    = azurerm_log_analytics_workspace.main.id
  key_vault_dns_zone  = azurerm_private_dns_zone.key_vault.id
  tags                = merge(local.tags, { Environment = each.key })

  hub = {
    network_id     = azurerm_virtual_network.hub.id
    network_name   = azurerm_virtual_network.hub.name
    resource_group = azurerm_resource_group.hub.name
    address_space  = var.hub_address_space
  }
}
