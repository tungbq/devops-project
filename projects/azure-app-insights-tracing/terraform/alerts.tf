locals {
  # The same file that the test runs, with the name and the limit of this shop
  why_orders_fail = replace(replace(file("${path.module}/../queries/why-orders-fail.kql"),
    "let app = \"shop\";", "let app = \"${var.entry_service}\";"),
    "let slow = 1000;", "let slow = ${var.slow_after_ms};",
  )
}

resource "azurerm_monitor_action_group" "main" {
  name                = "ag-${var.name}-tracing"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = var.name

  email_receiver {
    name          = "team"
    email_address = var.alert_email
  }
}

# One email per cause, and the email names the service and the cause
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "orders" {
  name                    = "orders-fail-or-are-slow"
  resource_group_name     = azurerm_resource_group.main.name
  location                = azurerm_resource_group.main.location
  scopes                  = [azurerm_log_analytics_workspace.main.id]
  description             = "Customers notice a problem. The dimensions Service and Cause say where to look"
  severity                = 1
  evaluation_frequency    = "PT5M"
  window_duration         = "PT5M"
  auto_mitigation_enabled = true
  skip_query_validation   = true # the tables appear with the first telemetry

  criteria {
    query                   = local.why_orders_fail
    time_aggregation_method = "Total"
    metric_measure_column   = "Orders"
    operator                = "GreaterThan"
    threshold               = var.orders_before_alert

    dimension {
      name     = "Service"
      operator = "Include"
      values   = ["*"]
    }
    dimension {
      name     = "Cause"
      operator = "Include"
      values   = ["*"]
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.main.id]
  }
}

# After the daily cap the shop runs blind, so somebody has to know
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "cap_reached" {
  name                    = "telemetry-stopped"
  resource_group_name     = azurerm_resource_group.main.name
  location                = azurerm_resource_group.main.location
  scopes                  = [azurerm_log_analytics_workspace.main.id]
  description             = "The daily cap was reached. No telemetry arrives until it resets"
  severity                = 2
  evaluation_frequency    = "PT15M"
  window_duration         = "PT15M"
  auto_mitigation_enabled = true

  criteria {
    query                   = <<-KQL
      _LogOperation
      | where Category =~ "Ingestion"
      | where Detail contains "OverQuota"
    KQL
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0
  }

  action {
    action_groups = [azurerm_monitor_action_group.main.id]
  }
}

# The same question, ready to click in the portal
resource "azurerm_log_analytics_query_pack" "main" {
  name                = "queries-${var.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
}

resource "azurerm_log_analytics_query_pack_query" "why_orders_fail" {
  query_pack_id = azurerm_log_analytics_query_pack.main.id
  display_name  = "Why do orders fail or take too long?"
  description   = "One line per cause: the service, the reason, and how many orders it hit"
  body          = local.why_orders_fail
}
