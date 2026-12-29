resource "azurerm_log_analytics_workspace" "main" {
  name                         = "log-${var.name}"
  resource_group_name          = azurerm_resource_group.logs.name
  location                     = var.location
  sku                          = "PerGB2018"
  retention_in_days            = 30 # included in the price
  daily_quota_gb               = var.daily_log_limit_gb
  local_authentication_enabled = false # read and write with Entra ID only
  tags                         = local.tags
}

# Who changed what in each subscription, and what the policies refused
resource "azurerm_monitor_diagnostic_setting" "activity" {
  for_each = local.subscription_ids

  name                       = "to-${azurerm_log_analytics_workspace.main.name}"
  target_resource_id         = "/subscriptions/${each.value}"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  dynamic "enabled_log" {
    for_each = ["Administrative", "Security", "Policy", "Alert"]
    content {
      category = enabled_log.value
    }
  }
}

resource "azurerm_consumption_budget_subscription" "main" {
  for_each = local.subscription_ids

  name            = "monthly-${var.name}"
  subscription_id = "/subscriptions/${each.value}"
  amount          = var.monthly_budget
  time_grain      = "Monthly"

  time_period {
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp())
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 80
    threshold_type = "Actual"
    contact_emails = [var.alert_email]
  }
  notification {
    operator       = "GreaterThan"
    threshold      = 100
    threshold_type = "Forecasted" # warns before the money is spent
    contact_emails = [var.alert_email]
  }

  lifecycle {
    ignore_changes = [time_period] # a new month must not create a new budget
  }
}
