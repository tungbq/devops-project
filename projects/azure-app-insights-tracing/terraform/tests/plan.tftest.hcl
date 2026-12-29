# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  override_during = plan

  # The provider checks the format of the IDs it is given
  mock_resource "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/log"
    }
  }
  mock_resource "azurerm_log_analytics_query_pack" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/queryPacks/queries"
    }
  }
  mock_resource "azurerm_monitor_action_group" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/actionGroups/ag"
    }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  alert_email     = "team@example.com"
}

run "the_alert_asks_exactly_the_tested_question" {
  command = plan

  assert {
    condition     = azurerm_monitor_scheduled_query_rules_alert_v2.orders.criteria[0].query == file("../queries/why-orders-fail.kql")
    error_message = "with the default settings, the alert must run the tested file unchanged"
  }
  assert {
    condition     = azurerm_log_analytics_query_pack_query.why_orders_fail.body == file("../queries/why-orders-fail.kql")
    error_message = "the saved query must be the tested file"
  }
  assert {
    condition     = toset(azurerm_monitor_scheduled_query_rules_alert_v2.orders.criteria[0].dimension[*].name) == toset(["Service", "Cause"])
    error_message = "the email must name the service and the cause"
  }
  assert {
    condition     = azurerm_monitor_scheduled_query_rules_alert_v2.orders.criteria[0].metric_measure_column == "Orders"
    error_message = "the alert must count orders, not lines"
  }
}

run "another_shop_can_change_the_name_and_the_limit" {
  command = plan

  variables {
    entry_service = "web"
    slow_after_ms = 2500
  }

  assert {
    condition = (
      strcontains(azurerm_monitor_scheduled_query_rules_alert_v2.orders.criteria[0].query, "let app = \"web\";") &&
      strcontains(azurerm_monitor_scheduled_query_rules_alert_v2.orders.criteria[0].query, "let slow = 2500;")
    )
    error_message = "the settings did not reach the query"
  }
}

run "the_bill_has_a_limit_and_somebody_is_told" {
  command = plan

  assert {
    condition     = azurerm_application_insights.main.workspace_id == azurerm_log_analytics_workspace.main.id && azurerm_log_analytics_workspace.main.daily_quota_gb == 1
    error_message = "all telemetry must go to the workspace with the daily cap"
  }
  assert {
    condition = alltrue([
      for alert in [azurerm_monitor_scheduled_query_rules_alert_v2.orders, azurerm_monitor_scheduled_query_rules_alert_v2.cap_reached] :
      contains(alert.action[0].action_groups, azurerm_monitor_action_group.main.id)
    ])
    error_message = "both alerts must send an email"
  }
}

run "refuses_to_run_without_a_cap" {
  command = plan

  variables {
    daily_cap_gb = -1
  }

  expect_failures = [var.daily_cap_gb]
}
