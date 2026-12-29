# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  source          = "../test/mocks/azurerm"
  override_during = plan
}
mock_provider "azurerm" {
  alias           = "workload"
  source          = "../test/mocks/azurerm"
  override_during = plan
}

variables {
  name                     = "lz"
  location                 = "southeastasia"
  platform_subscription_id = "00000000-0000-0000-0000-00000000000a"
  state_resource_group_id  = "/subscriptions/00000000-0000-0000-0000-00000000000a/resourceGroups/rg-lz-state"
  alert_email              = "team@example.com"
  pipeline_principal_ids   = { plan = "11111111-0000-0000-0000-000000000001", apply = "11111111-0000-0000-0000-000000000002" }
  group_ids = {
    platform = "44444444-0000-0000-0000-000000000001"
    security = "44444444-0000-0000-0000-000000000002"
    teams    = { app = "44444444-0000-0000-0000-000000000003" }
  }
}

run "policies_refuse_and_do_not_only_report" {
  command = plan

  assert {
    condition     = length(azurerm_subscription_policy_assignment.main) == 7 && alltrue([for p in azurerm_subscription_policy_assignment.main : coalesce(p.enforce, true)])
    error_message = "all policies must be enforced"
  }
  # These definitions only report unless they are told to deny. The tag and network card policies always deny
  assert {
    condition = alltrue([
      for name in ["allowed-regions", "allowed-group-regions", "no-public-storage", "no-public-vault"] :
      try(jsondecode(azurerm_subscription_policy_assignment.main["${var.platform_subscription_id}/${name}"].parameters).effect.value, "") == "Deny"
    ])
    error_message = "the policies must deny, not just report"
  }
  assert {
    condition     = jsondecode(azurerm_subscription_policy_assignment.main["${var.platform_subscription_id}/allowed-regions"].parameters).listOfAllowedLocations.value == ["southeastasia"]
    error_message = "only the region of the landing zone is allowed by default"
  }
  assert {
    condition = toset([for p in azurerm_subscription_policy_assignment.main : p.name if length(coalesce(p.not_scopes, [])) > 0]) == toset(["no-public-storage"]) && (
      azurerm_subscription_policy_assignment.main["${var.platform_subscription_id}/no-public-storage"].not_scopes == tolist([var.state_resource_group_id])
    )
    error_message = "the state storage must be the only exception"
  }
  assert {
    condition = alltrue([for group in concat([azurerm_resource_group.hub, azurerm_resource_group.logs], [for s in module.spoke : s.groups.team], [for s in module.spoke : s.groups.network]) :
      contains(keys(group.tags), "Project") && contains(keys(group.tags), "Environment")
    ])
    error_message = "our own resource groups must carry the tags that the policy asks for"
  }
}

run "two_subscriptions_get_the_same_rules" {
  command = plan

  variables {
    workload_subscription_id = "00000000-0000-0000-0000-00000000000b"
  }

  assert {
    condition     = length(azurerm_subscription_policy_assignment.main) == 14 && length(azurerm_monitor_diagnostic_setting.activity) == 2 && length(azurerm_consumption_budget_subscription.main) == 2
    error_message = "each subscription needs the policies, the activity log and a budget"
  }
  assert {
    condition     = length(azurerm_subscription_policy_assignment.main["${var.workload_subscription_id}/no-public-storage"].not_scopes) == 0
    error_message = "Azure refuses an exception from another subscription"
  }
}

run "management_group_replaces_the_subscription_policies" {
  command = plan

  variables {
    management_group_id = "/providers/Microsoft.Management/managementGroups/lz"
  }

  assert {
    condition     = length(azurerm_management_group_policy_assignment.main) == 7 && length(azurerm_subscription_policy_assignment.main) == 0
    error_message = "policies belong to the management group, once"
  }
}

run "roles_go_to_groups_and_are_small" {
  command = plan

  assert {
    condition = alltrue([
      for r in concat(values(azurerm_role_assignment.platform_reads), values(azurerm_role_assignment.security_reads_findings), [azurerm_role_assignment.security_reads_logs], flatten([for s in module.spoke : s.access.team])) :
      r.principal_type == "Group"
    ])
    error_message = "people must get their roles through a group"
  }
  assert {
    condition     = alltrue([for r in azurerm_role_assignment.platform_reads : r.role_definition_name == "Reader"])
    error_message = "people read, the pipeline changes"
  }
  assert {
    condition     = alltrue([for s in module.spoke : s.access.app.role_definition_name == "Key Vault Secrets User" && endswith(s.access.app.scope, "/vaults/kv")])
    error_message = "the app identity may only read the secrets of its own vault"
  }
  assert {
    condition     = alltrue(flatten([for s in module.spoke : [for r in s.access.team : length(split("/", r.scope)) >= 5]]))
    error_message = "a team must not have rights on the whole subscription"
  }
  # Bootstrap only lets the pipeline assign the roles in this file
  assert {
    condition = alltrue([
      for r in concat(values(azurerm_role_assignment.platform_reads), values(azurerm_role_assignment.security_reads_findings), [azurerm_role_assignment.security_reads_logs], flatten([for s in module.spoke : concat(s.access.team, [s.access.app])])) :
      contains(keys(jsondecode(file("${path.module}/roles.json"))), r.role_definition_name)
    ])
    error_message = "every role must be in roles.json, or the pipeline cannot assign it"
  }
}

run "logs_are_kept_and_stay_free" {
  command = plan

  assert {
    condition     = alltrue([for s in module.spoke : anytrue([for log in s.access.audit.enabled_log : log.category_group == "audit"])])
    error_message = "every key vault must log who read what"
  }
  assert {
    condition     = alltrue([for d in azurerm_monitor_diagnostic_setting.activity : contains([for log in d.enabled_log : log.category], "Administrative")])
    error_message = "changes in the subscription must be logged"
  }
  assert {
    condition     = azurerm_log_analytics_workspace.main.daily_quota_gb * 31 <= 5 && azurerm_log_analytics_workspace.main.daily_quota_gb > 0
    error_message = "the default must stay inside the free 5 GB a month"
  }
}

run "someone_hears_about_costs" {
  command = plan

  assert {
    condition = alltrue([for b in azurerm_consumption_budget_subscription.main :
      length(b.notification) == 2 && alltrue([for n in b.notification : contains(coalesce(n.contact_emails, []), "team@example.com")]) && contains([for n in b.notification : n.threshold_type], "Forecasted")
    ])
    error_message = "the budget must send an email, also before the money is spent"
  }
}
