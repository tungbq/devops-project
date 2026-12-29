# Runs without any account: all providers are mocked and only the plan is checked
mock_provider "azurerm" {
  source          = "../test/mocks/azurerm"
  override_during = plan
}
mock_provider "azurerm" {
  alias           = "workload"
  source          = "../test/mocks/azurerm"
  override_during = plan
}
mock_provider "azuread" {
  source          = "../test/mocks/azuread"
  override_during = plan
}
mock_provider "azuredevops" {
  source          = "../test/mocks/azuredevops"
  override_during = plan
}

# Different IDs, to see who gets what
override_resource {
  target          = azurerm_user_assigned_identity.pipeline["plan"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-00000000000a/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/plan", principal_id = "11111111-0000-0000-0000-000000000001", client_id = "66666666-0000-0000-0000-000000000001" }
}
override_resource {
  target          = azurerm_user_assigned_identity.pipeline["apply"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-00000000000a/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/apply", principal_id = "11111111-0000-0000-0000-000000000002", client_id = "66666666-0000-0000-0000-000000000002" }
}

variables {
  platform_subscription_id = "00000000-0000-0000-0000-00000000000a"
  azure_devops_url         = "https://dev.azure.com/example"
  alert_email              = "team@example.com"
  approvers                = ["reviewer@example.com"]
}

run "pull_requests_can_only_read" {
  command = plan

  assert {
    condition = toset([for r in concat(values(azurerm_role_assignment.pipeline), values(azurerm_role_assignment.pipeline_assigns_roles)) :
      r.role_definition_name if r.principal_id == azurerm_user_assigned_identity.pipeline["plan"].principal_id
    ]) == toset(["Reader"])
    error_message = "the plan identity runs code from pull requests, so it may only read"
  }
  assert {
    condition     = azurerm_role_assignment.pipeline_state["plan"].role_definition_name == "Storage Blob Data Reader"
    error_message = "the plan identity must not write to the state"
  }
}

run "the_pipeline_is_not_owner" {
  command = plan

  assert {
    condition = length(setintersection(toset([for r in azurerm_role_assignment.pipeline : r.role_definition_name]),
    ["Owner", "User Access Administrator", "Role Based Access Control Administrator"])) == 0
    error_message = "no pipeline identity may get a role that can assign any role"
  }
  assert {
    condition = alltrue([for r in azurerm_role_assignment.pipeline_assigns_roles :
      strcontains(coalesce(r.condition, "-"), "roleAssignments/write") && strcontains(coalesce(r.condition, "-"), "roleAssignments/delete") && r.condition_version == "2.0"
    ])
    error_message = "the right to assign roles must be limited by a condition"
  }
  # Owner, User Access Administrator, Role Based Access Control Administrator
  assert {
    condition = alltrue([for id in ["8e3af657-a8ff-443c-a75c-2fe8c4bcb635", "18d7d88d-d35e-4fb5-a5c3-7773c20a72d9", "f58310d9-a9f6-439a-9e8d-f62e7b41a168"] :
      !strcontains(local.role_limit, id)
    ]) && !strcontains(local.role_limit, "'User'")
    error_message = "the pipeline must not be able to create an Owner, or give a role to a person"
  }
}

run "the_state_is_protected" {
  command = plan

  assert {
    condition     = azurerm_storage_account.state.shared_access_key_enabled == false && azurerm_storage_account.state.allow_nested_items_to_be_public == false
    error_message = "the state must only open with a Microsoft Entra sign-in"
  }
  assert {
    condition     = azurerm_storage_account.state.blob_properties[0].versioning_enabled
    error_message = "a broken state must be recoverable"
  }
  assert {
    condition     = azurerm_management_lock.state.lock_level == "ReadOnly" && azurerm_management_lock.state.scope == azurerm_storage_account.state.id
    error_message = "the pipeline must not be able to switch the storage keys on"
  }
  assert {
    condition     = toset(keys(azurerm_role_assignment.pipeline_state)) == toset(["plan", "apply"]) && toset(keys(azurerm_storage_container.state)) == toset(["bootstrap", "landing-zone"])
    error_message = "bootstrap needs a container of its own"
  }
}

run "one_subscription_is_enough" {
  command = plan

  assert {
    condition     = length(azurerm_management_group.root) == 0 && keys(azurerm_role_assignment.pipeline) == ["apply/Contributor/platform", "apply/Resource Policy Contributor/platform", "plan/Reader/platform"]
    error_message = "without a second subscription nothing may be assigned twice"
  }
  assert {
    condition     = jsondecode(local.settings).management_group_id == null && jsondecode(local.settings).workload_subscription_id == null
    error_message = "the landing zone must know that there is one subscription"
  }
  assert {
    condition     = alltrue([for name in keys(jsondecode(local.settings)) : strcontains(file("${path.module}/../terraform/variables.tf"), "variable \"${name}\"")])
    error_message = "the landing zone must know every setting that bootstrap passes on"
  }
}

run "management_groups_hold_both_subscriptions" {
  command = plan

  variables {
    use_management_groups    = true
    workload_subscription_id = "00000000-0000-0000-0000-00000000000b"
  }

  assert {
    condition = length(azurerm_management_group.child) == 2 && (
      azurerm_management_group_subscription_association.platform[0].subscription_id == "/subscriptions/${var.platform_subscription_id}" &&
      azurerm_management_group_subscription_association.workload[0].subscription_id == "/subscriptions/${var.workload_subscription_id}"
    )
    error_message = "each subscription needs its place in the tree"
  }
  assert {
    condition     = alltrue([for r in azurerm_role_assignment.pipeline : startswith(r.scope, "/providers/Microsoft.Management/")])
    error_message = "with management groups, rights are given once, at the top"
  }
}
