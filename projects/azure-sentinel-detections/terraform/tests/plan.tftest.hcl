# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  override_during = plan

  # The provider checks the format of the IDs it is given
  mock_resource "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/log"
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
  alert_email     = "security@example.com"
  key_vault_ids   = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.KeyVault/vaults/kv-shop"]
}

run "every_rule_file_is_deployed_and_switched_on" {
  command = plan

  assert {
    condition = (
      length(fileset("../rules", "*.kql")) > 0 &&
      toset([for f in fileset("../rules", "*.kql") : trimsuffix(f, ".kql")]) == toset(keys(azurerm_sentinel_alert_rule_scheduled.main))
    )
    error_message = "every .kql file needs an entry in rules.json, and every entry a file"
  }
  assert {
    condition     = alltrue([for name, rule in azurerm_sentinel_alert_rule_scheduled.main : rule.enabled && rule.query == file("../rules/${name}.kql")])
    error_message = "every rule must be on and run exactly the tested query"
  }
  assert {
    condition     = alltrue([for rule in azurerm_sentinel_alert_rule_scheduled.main : rule.incident[0].create_incident_enabled && rule.trigger_operator == "GreaterThan" && rule.trigger_threshold == 0])
    error_message = "one result must be enough to open an incident"
  }
}

run "every_table_the_rules_read_is_filled" {
  command = plan

  assert {
    condition     = toset(azurerm_monitor_aad_diagnostic_setting.entra.enabled_log[*].category) == toset(["SignInLogs", "AuditLogs"])
    error_message = "the rules need sign-ins and directory changes"
  }
  assert {
    condition = (
      azurerm_monitor_diagnostic_setting.subscription.target_resource_id == "/subscriptions/${var.subscription_id}" &&
      contains(azurerm_monitor_diagnostic_setting.subscription.enabled_log[*].category, "Administrative")
    )
    error_message = "the rules need the activity log of the subscription"
  }
  assert {
    condition = alltrue([
      for id in var.key_vault_ids :
      azurerm_monitor_diagnostic_setting.key_vault[basename(id)].log_analytics_destination_type == "Dedicated" &&
      contains(azurerm_monitor_diagnostic_setting.key_vault[basename(id)].enabled_log[*].category, "AuditEvent")
    ])
    error_message = "every key vault must report to the table AZKVAuditLogs"
  }
}

run "the_bill_has_a_limit_and_somebody_is_told" {
  command = plan

  assert {
    condition     = azurerm_log_analytics_workspace.main.daily_quota_gb == 5 && azurerm_log_analytics_workspace.main.retention_in_days == 90
    error_message = "the workspace needs a daily cap, and only the 90 days that cost nothing extra"
  }
  assert {
    condition     = azurerm_log_analytics_workspace.main.local_authentication_enabled == false
    error_message = "nobody should be able to write false logs with a shared key"
  }
  assert {
    condition = alltrue([
      for alert in [azurerm_monitor_scheduled_query_rules_alert_v2.incident, azurerm_monitor_scheduled_query_rules_alert_v2.cap_reached] :
      contains(alert.action[0].action_groups, azurerm_monitor_action_group.main.id)
    ])
    error_message = "a new incident and a reached cap must both send an email"
  }
}

run "refuses_to_run_without_a_cap" {
  command = plan

  variables {
    daily_cap_gb = -1
  }

  expect_failures = [var.daily_cap_gb]
}
