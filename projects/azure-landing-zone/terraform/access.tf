# People read. Changes go through the pipeline.
# The pipeline can only hand out the roles in roles.json, and only to groups and identities (see bootstrap)
resource "azurerm_role_assignment" "platform_reads" {
  for_each = local.subscription_ids

  scope                = "/subscriptions/${each.value}"
  role_definition_name = "Reader"
  principal_id         = var.group_ids.platform
  principal_type       = "Group"
}

resource "azurerm_role_assignment" "security_reads_findings" {
  for_each = local.subscription_ids

  scope                = "/subscriptions/${each.value}"
  role_definition_name = "Security Reader"
  principal_id         = var.group_ids.security
  principal_type       = "Group"
}

resource "azurerm_role_assignment" "security_reads_logs" {
  scope                = azurerm_log_analytics_workspace.main.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = var.group_ids.security
  principal_type       = "Group"
}
