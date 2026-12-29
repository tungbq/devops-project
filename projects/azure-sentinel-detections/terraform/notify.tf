resource "azurerm_monitor_action_group" "main" {
  name                = "ag-${var.name}-sentinel"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = var.name

  email_receiver {
    name          = "security"
    email_address = var.alert_email
  }
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "incident" {
  name                    = "new-incident"
  resource_group_name     = azurerm_resource_group.main.name
  location                = azurerm_resource_group.main.location
  scopes                  = [azurerm_sentinel_log_analytics_workspace_onboarding.main.workspace_id]
  description             = "Sentinel opened an incident"
  severity                = 1
  evaluation_frequency    = "PT5M"
  window_duration         = "PT10M"
  auto_mitigation_enabled = true # one email per incident, not one per check
  skip_query_validation   = true # the table may not exist before the first incident

  criteria {
    query                   = <<-KQL
      SecurityIncident
      | where Status == "New"
      | project TimeGenerated, Incident = tostring(IncidentNumber), Title
    KQL
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    dimension {
      name     = "Incident"
      operator = "Include"
      values   = ["*"]
    }
    dimension {
      name     = "Title"
      operator = "Include"
      values   = ["*"]
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.main.id]
  }
}

# After the daily cap no rule can fire, so somebody has to know
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "cap_reached" {
  name                    = "log-collection-stopped"
  resource_group_name     = azurerm_resource_group.main.name
  location                = azurerm_resource_group.main.location
  scopes                  = [azurerm_log_analytics_workspace.main.id]
  description             = "The daily cap was reached. Sentinel is blind until the cap resets"
  severity                = 1
  evaluation_frequency    = "PT5M"
  window_duration         = "PT5M"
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
