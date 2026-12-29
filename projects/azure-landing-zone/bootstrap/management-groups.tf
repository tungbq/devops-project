# Free, and what is assigned at the top reaches every subscription below.
# A new account has one subscription, and then this step can wait
resource "azurerm_management_group" "root" {
  count = var.use_management_groups ? 1 : 0

  name         = var.name
  display_name = "Landing zone"
}

resource "azurerm_management_group" "child" {
  for_each = var.use_management_groups ? { platform = "Platform", workloads = "Workloads" } : {}

  name                       = "${var.name}-${each.key}"
  display_name               = each.value
  parent_management_group_id = azurerm_management_group.root[0].id
}

resource "azurerm_management_group_subscription_association" "platform" {
  count = var.use_management_groups ? 1 : 0

  management_group_id = azurerm_management_group.child["platform"].id
  subscription_id     = "/subscriptions/${var.platform_subscription_id}"
}

resource "azurerm_management_group_subscription_association" "workload" {
  count = var.use_management_groups && var.workload_subscription_id != null ? 1 : 0

  management_group_id = azurerm_management_group.child["workloads"].id
  subscription_id     = "/subscriptions/${local.workload_subscription_id}"
}
