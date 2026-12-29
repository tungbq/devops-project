# The way of a change to Azure: repository, review, approval. Also reads the pipeline files,
# because a gate only works when the pipeline goes through it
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

override_resource {
  target          = azuredevops_serviceendpoint_azurerm.pipeline["apply"]
  override_during = plan
  values          = { id = "77777777-0000-0000-0000-000000000002" }
}
override_resource {
  target          = azuredevops_build_definition.main["deploy"]
  override_during = plan
  values          = { id = "1" }
}

variables {
  platform_subscription_id = "00000000-0000-0000-0000-00000000000a"
  azure_devops_url         = "https://dev.azure.com/example"
  alert_email              = "team@example.com"
  approvers                = ["reviewer@example.com"]
}

run "main_is_protected" {
  command = plan

  assert {
    condition = alltrue([for p in [azuredevops_branch_policy_min_reviewers.main, azuredevops_branch_policy_build_validation.main, azuredevops_branch_policy_comment_resolution.main, azuredevops_branch_policy_merge_types.main] :
      p.enabled && p.blocking && p.settings[0].scope[0].repository_ref == "refs/heads/main"
    ])
    error_message = "every branch policy must be on, and must block"
  }
  assert {
    condition = azuredevops_branch_policy_min_reviewers.main.settings[0].reviewer_count >= 1 && (
      !azuredevops_branch_policy_min_reviewers.main.settings[0].submitter_can_vote &&
      azuredevops_branch_policy_min_reviewers.main.settings[0].last_pusher_cannot_approve &&
      azuredevops_branch_policy_min_reviewers.main.settings[0].on_push_reset_approved_votes
    )
    error_message = "somebody else must review the final version of a change"
  }
  assert {
    condition     = tostring(azuredevops_branch_policy_build_validation.main.settings[0].build_definition_id) == "1"
    error_message = "the pull request must run the checks and the plan"
  }
}

run "azure_waits_for_a_person" {
  command = plan

  assert {
    condition     = one(azuredevops_check_approval.azure[*].target_resource_type) == "environment" && one(azuredevops_check_approval.azure[*].approvers) == tolist(["55555555-0000-0000-0000-000000000001"])
    error_message = "every change to Azure needs an approval"
  }
  assert {
    condition     = one(azuredevops_check_approval.azure[*].requester_can_approve) == false
    error_message = "nobody may approve their own change"
  }
  assert {
    condition     = alltrue([for kind in ["environment", "endpoint"] : try(azuredevops_check_branch_control.main_only[kind].allowed_branches, "") == "refs/heads/main"])
    error_message = "only main may reach the connection that can change Azure"
  }
  assert {
    condition = toset([for a in azuredevops_pipeline_authorization.connection : a.pipeline_id if a.resource_id == azuredevops_serviceendpoint_azurerm.pipeline["apply"].id]) == toset([1]) && (
      alltrue([for a in azuredevops_pipeline_authorization.connection : a.pipeline_id != null])
    )
    error_message = "only the deploy pipeline may use the connection that can change Azure"
  }
}

run "no_secret_is_stored" {
  command = plan

  assert {
    condition = alltrue([for c in azuredevops_serviceendpoint_azurerm.pipeline :
      c.service_endpoint_authentication_scheme == "WorkloadIdentityFederation" && c.credentials[0].serviceprincipalkey == null
    ])
    error_message = "the pipeline must sign in without a stored secret"
  }
  assert {
    condition     = toset(keys(azurerm_federated_identity_credential.pipeline)) == toset(["plan", "apply"])
    error_message = "Azure must trust both connections"
  }
}

run "the_pipeline_goes_through_the_gates" {
  command = plan

  assert {
    condition = alltrue([
      for stage in yamldecode(file("${path.module}/../azure-pipelines.yml")).stages : stage.stage == "Apply" if strcontains(jsonencode(stage), azuredevops_serviceendpoint_azurerm.pipeline["apply"].service_endpoint_name)
    ])
    error_message = "only the stage Apply may use the connection that can change Azure"
  }
  assert {
    condition     = try(yamldecode(file("${path.module}/../azure-pipelines.yml")).stages[2].jobs[0].environment, "") == azuredevops_environment.azure.name
    error_message = "the stage Apply must use the environment with the approval"
  }
  assert {
    condition     = strcontains(yamldecode(file("${path.module}/../azure-pipelines.yml")).stages[2].condition, "eq(variables['Build.SourceBranch'], 'refs/heads/main')")
    error_message = "a pull request must never apply"
  }
  assert {
    condition     = strcontains(jsonencode(yamldecode(file("${path.module}/../azure-pipelines.yml")).stages[2]), "\"artifact\":\"plan\"")
    error_message = "the stage Apply must use the plan that was approved"
  }
  assert {
    condition     = yamldecode(file("${path.module}/../azure-pipelines-drift.yml")).schedules[0].always && !strcontains(file("${path.module}/../azure-pipelines-drift.yml"), "landing-zone-apply")
    error_message = "the drift check must run every night and only read"
  }
}

run "one_person_can_try_it" {
  command = plan

  variables {
    allow_self_approval = true
  }

  assert {
    condition     = one(azuredevops_check_approval.azure[*].requester_can_approve) && azuredevops_branch_policy_min_reviewers.main.settings[0].submitter_can_vote
    error_message = "with allow_self_approval, one person must be able to finish a change"
  }
}
