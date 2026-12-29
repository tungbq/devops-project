# How the pipeline signs in to Azure. The names are used in the pipeline files
resource "azuredevops_serviceendpoint_azurerm" "pipeline" {
  for_each = azurerm_user_assigned_identity.pipeline

  project_id                             = azuredevops_project.main.id
  service_endpoint_name                  = "landing-zone-${each.key}"
  description                            = each.key == "plan" ? "Can only read" : "Can change Azure, only from main"
  service_endpoint_authentication_scheme = "WorkloadIdentityFederation"
  azurerm_spn_tenantid                   = data.azurerm_client_config.current.tenant_id
  azurerm_subscription_id                = var.platform_subscription_id
  azurerm_subscription_name              = data.azurerm_subscription.platform.display_name

  credentials {
    serviceprincipalid = each.value.client_id
  }
}

# Each connection opens only for the pipelines that need it
resource "azuredevops_pipeline_authorization" "connection" {
  for_each = {
    deploy-plans  = { connection = "plan", pipeline = "deploy" }
    deploy-applys = { connection = "apply", pipeline = "deploy" }
    drift-plans   = { connection = "plan", pipeline = "drift" }
  }

  project_id  = azuredevops_project.main.id
  type        = "endpoint"
  resource_id = azuredevops_serviceendpoint_azurerm.pipeline[each.value.connection].id
  pipeline_id = azuredevops_build_definition.main[each.value.pipeline].id
}

resource "azuredevops_environment" "azure" {
  project_id  = azuredevops_project.main.id
  name        = "landing-zone"
  description = "Every change to Azure waits here for a person"
}

resource "azuredevops_pipeline_authorization" "environment" {
  project_id  = azuredevops_project.main.id
  type        = "environment"
  resource_id = azuredevops_environment.azure.id
  pipeline_id = azuredevops_build_definition.main["deploy"].id
}

data "azuredevops_users" "approver" {
  for_each = toset(var.approvers)

  principal_name = each.value

  lifecycle {
    postcondition {
      condition     = length(self.users) == 1
      error_message = "${each.value} is not a user of this Azure DevOps organization."
    }
  }
}

resource "azuredevops_check_approval" "azure" {
  project_id            = azuredevops_project.main.id
  target_resource_type  = "environment"
  target_resource_id    = azuredevops_environment.azure.id
  approvers             = [for found in data.azuredevops_users.approver : one(found.users).id]
  requester_can_approve = var.allow_self_approval
  instructions          = "Read the plan of this run first. Exactly that plan will be applied."
  timeout               = 1440 # an old plan is a wrong plan
}

# Someone could leave the environment out of a branch and use the connection directly.
# So the connection itself refuses every branch but main
resource "azuredevops_check_branch_control" "main_only" {
  for_each = {
    environment = azuredevops_environment.azure.id
    endpoint    = azuredevops_serviceendpoint_azurerm.pipeline["apply"].id
  }

  project_id           = azuredevops_project.main.id
  display_name         = "Only from main"
  target_resource_type = each.key
  target_resource_id   = each.value
  allowed_branches     = azuredevops_git_repository.main.default_branch
}

# Two changes at once would plan against a state that is about to change
resource "azuredevops_check_exclusive_lock" "azure" {
  project_id           = azuredevops_project.main.id
  target_resource_type = "environment"
  target_resource_id   = azuredevops_environment.azure.id
}
