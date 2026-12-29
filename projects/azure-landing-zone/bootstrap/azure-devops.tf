resource "azuredevops_project" "main" {
  name        = "landing-zone"
  description = "Azure foundation as code"
  visibility  = "private"
}

resource "azuredevops_project_pipeline_settings" "main" {
  project_id                           = azuredevops_project.main.id
  enforce_job_scope                    = true # a pipeline cannot reach other projects
  enforce_referenced_repo_scoped_token = true
  enforce_settable_var                 = true # nobody can change a variable when starting a run
}

resource "azuredevops_git_repository" "main" {
  project_id     = azuredevops_project.main.id
  name           = "landing-zone-code"
  default_branch = "refs/heads/main"

  initialization {
    init_type = "Clean" # an empty main, so that even the first change is a pull request
  }

  lifecycle {
    ignore_changes = [initialization]
  }
}

# Names and IDs the landing zone needs. Nothing here is secret
locals {
  settings = jsonencode({
    name                     = var.name
    location                 = var.location
    platform_subscription_id = var.platform_subscription_id
    workload_subscription_id = var.workload_subscription_id
    management_group_id      = one(azurerm_management_group.root[*].id)
    state_resource_group_id  = azurerm_resource_group.state.id
    alert_email              = var.alert_email
    pipeline_principal_ids   = { for name, identity in azurerm_user_assigned_identity.pipeline : name => identity.principal_id }
    group_ids = {
      platform = azuread_group.main["platform"].object_id
      security = azuread_group.main["security"].object_id
      teams    = { for team in var.teams : team => azuread_group.main["team-${team}"].object_id }
    }
  })
}

resource "azuredevops_build_definition" "main" {
  for_each = { deploy = "azure-pipelines.yml", drift = "azure-pipelines-drift.yml" }

  project_id = azuredevops_project.main.id
  name       = each.key

  repository {
    repo_type   = "TfsGit"
    repo_id     = azuredevops_git_repository.main.id
    branch_name = azuredevops_git_repository.main.default_branch
    yml_path    = each.value
  }

  ci_trigger {
    use_yaml = true
  }

  variable {
    name           = "SETTINGS"
    value          = local.settings
    allow_override = false
  }
  variable {
    name           = "STATE_ACCOUNT"
    value          = azurerm_storage_account.state.name
    allow_override = false
  }
}
