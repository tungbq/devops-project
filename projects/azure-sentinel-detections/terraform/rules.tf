locals {
  rules = jsondecode(file("${path.module}/../rules/rules.json"))
}

# The same files that the test runs
resource "azurerm_sentinel_alert_rule_scheduled" "main" {
  for_each = local.rules

  name                       = each.key
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.main.workspace_id
  display_name               = each.value.title
  description                = each.value.description
  severity                   = each.value.severity
  tactics                    = each.value.tactics
  techniques                 = each.value.techniques
  query                      = file("${path.module}/../rules/${each.key}.kql")
  query_frequency            = each.value.frequency
  query_period               = each.value.period
  enabled                    = true
  trigger_operator           = "GreaterThan"
  trigger_threshold          = 0 # one result is enough

  event_grouping {
    aggregation_method = "AlertPerResult"
  }

  alert_details_override {
    display_name_format = "${each.value.title}: {{Account}} from {{IPAddress}}"
  }

  # Each run looks back further than the last run, so that late logs are not missed.
  # Grouping keeps the repeated alerts about one person and address in one incident.
  incident {
    create_incident_enabled = true
    grouping {
      enabled                = true
      entity_matching_method = "AllEntities"
      lookback_duration      = "PT5H"
    }
  }

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "Name"
      column_name = "AccountName"
    }
    field_mapping {
      identifier  = "UPNSuffix"
      column_name = "UPNSuffix"
    }
  }
  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "AadUserId"
      column_name = "AadUserId"
    }
  }
  entity_mapping {
    entity_type = "IP"
    field_mapping {
      identifier  = "Address"
      column_name = "IPAddress"
    }
  }
}
