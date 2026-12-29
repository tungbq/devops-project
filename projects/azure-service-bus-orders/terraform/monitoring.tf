resource "azurerm_log_analytics_workspace" "main" {
  name                = "log-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = local.production ? 90 : 30
  tags                = local.tags
}

resource "azurerm_monitor_action_group" "email" {
  name                = "ag-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = substr(var.name, 0, 12)
  tags                = local.tags

  email_receiver {
    name          = "team"
    email_address = var.alert_email
  }
}

resource "azurerm_monitor_metric_alert" "dead_letters" {
  name                = "dead-letters-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  description         = "At least one message was set aside and needs a person"
  scopes              = [azurerm_servicebus_namespace.main.id]
  severity            = 1
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.ServiceBus/namespaces"
    metric_name      = "DeadletteredMessages"
    aggregation      = "Maximum"
    operator         = "GreaterThan"
    threshold        = 0

    dimension {
      name     = "EntityName"
      operator = "Include"
      values   = [azurerm_servicebus_queue.orders.name]
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.email.id
  }
}

# The shop writes this line when an order is not done after 15 minutes. Service Bus has no metric for waiting time
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "late_orders" {
  name                    = "late-orders-${local.suffix}"
  resource_group_name     = azurerm_resource_group.main.name
  location                = azurerm_resource_group.main.location
  description             = "Orders wait too long. The queue, the workers or the invoice system may be down"
  scopes                  = [azurerm_log_analytics_workspace.main.id]
  severity                = 1
  evaluation_frequency    = "PT5M"
  window_duration         = "PT5M"
  auto_mitigation_enabled = true
  skip_query_validation   = true # the table appears with the first log line
  tags                    = local.tags

  criteria {
    query                   = "ContainerAppConsoleLogs_CL | where Log_s has 'LATE_ORDERS'"
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0
  }

  action {
    action_groups = [azurerm_monitor_action_group.email.id]
  }
}
