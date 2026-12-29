# Run once by a person with the Owner role. Everything that gives the pipeline its power is here,
# outside its reach, so that a change in the pipeline cannot give itself more rights.
data "azurerm_client_config" "current" {}

data "azurerm_subscription" "platform" {}

data "azurerm_subscription" "workload" {
  provider = azurerm.workload
}

locals {
  workload_subscription_id = coalesce(var.workload_subscription_id, var.platform_subscription_id)

  tags = {
    Project     = var.name
    Environment = "bootstrap"
    ManagedBy   = "terraform"
  }

  # Where the pipeline may work: the management group, or each subscription
  scopes = var.use_management_groups ? { all = azurerm_management_group.root[0].id } : merge(
    { platform = "/subscriptions/${var.platform_subscription_id}" },
    var.workload_subscription_id == null ? {} : { workload = "/subscriptions/${var.workload_subscription_id}" },
  )
}

resource "azurerm_resource_group" "state" {
  name     = "rg-${var.name}-state"
  location = var.location
  tags     = local.tags
}
