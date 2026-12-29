resource "azurerm_monitor_action_group" "email" {
  name                = "ag-${var.name}"
  resource_group_name = azurerm_resource_group.global.name
  short_name          = var.name
  tags                = local.tags

  email_receiver {
    name          = "team"
    email_address = var.alert_email
  }
}

# Wakes the person who decides about the database
resource "azurerm_monitor_metric_alert" "region_down" {
  name                = "region-down-${var.name}"
  resource_group_name = azurerm_resource_group.global.name
  description         = "A region fails the health checks of Front Door"
  scopes              = [azurerm_cdn_frontdoor_profile.main.id]
  severity            = 0
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.Cdn/profiles"
    metric_name      = "OriginHealthPercentage"
    aggregation      = "Average"
    operator         = "LessThan"
    threshold        = 50

    dimension {
      name     = "Origin"
      operator = "Include"
      values   = ["*"] # look at each region on its own
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.email.id
  }
}

# How far the copy is behind is how much would be lost. Only the server that is the copy reports it
resource "azurerm_monitor_metric_alert" "copy_behind" {
  for_each = { a = module.region_a.server_id, b = module.region_b.server_id }

  name                = "copy-behind-${var.name}-${each.key}"
  resource_group_name = azurerm_resource_group.global.name
  description         = "The database copy is more than 5 minutes behind"
  scopes              = [each.value]
  severity            = 1
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.DBforPostgreSQL/flexibleServers"
    metric_name      = "physical_replication_delay_in_seconds"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 300
  }

  action {
    action_group_id = azurerm_monitor_action_group.email.id
  }
}
