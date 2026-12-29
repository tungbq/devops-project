# People get their rights through groups. Who is a member is managed in Microsoft Entra, not here
resource "azuread_group" "main" {
  for_each = merge(
    { platform = "Runs the landing zone", security = "Reads logs and findings" },
    { for team in var.teams : "team-${team}" => "Works in the spoke ${team}" },
  )

  display_name            = "${var.name}-${each.key}"
  description             = each.value
  security_enabled        = true
  prevent_duplicate_names = true
  owners                  = [data.azurerm_client_config.current.object_id]
  members                 = each.key == "platform" ? [data.azurerm_client_config.current.object_id] : []

  lifecycle {
    ignore_changes = [members, owners]
  }
}

# Two identities: every pull request may look, only an approved change may touch
resource "azurerm_user_assigned_identity" "pipeline" {
  for_each = toset(["plan", "apply"])

  name                = "id-${var.name}-pipeline-${each.value}"
  resource_group_name = azurerm_resource_group.state.name
  location            = azurerm_resource_group.state.location
  tags                = local.tags
}

# Azure trusts tokens that Azure DevOps issues for this one service connection. No secret is stored
resource "azurerm_federated_identity_credential" "pipeline" {
  for_each = azurerm_user_assigned_identity.pipeline

  name                      = "azure-devops"
  user_assigned_identity_id = each.value.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azuredevops_serviceendpoint_azurerm.pipeline[each.key].workload_identity_federation_issuer
  subject                   = azuredevops_serviceendpoint_azurerm.pipeline[each.key].workload_identity_federation_subject
}

locals {
  pipeline_roles = {
    plan  = ["Reader"]
    apply = ["Contributor", "Resource Policy Contributor"]
  }

  # The pipeline has to assign roles, but could then make itself Owner.
  # This limits it to the roles the landing zone uses, and to groups and identities, never people
  assignable_roles = join(", ", values(jsondecode(file("${path.module}/../terraform/roles.json"))))
  role_limit = join(" AND ", [
    for action, source in { write = "Request", delete = "Resource" } : join("", [
      "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/${action}'})) OR (",
      "@${source}[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.assignable_roles}} AND ",
      "@${source}[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'Group', 'ServicePrincipal'}))",
    ])
  ])
}

resource "azurerm_role_assignment" "pipeline" {
  for_each = merge([
    for identity, roles in local.pipeline_roles : {
      for pair in setproduct(roles, keys(local.scopes)) : "${identity}/${pair[0]}/${pair[1]}" => { identity = identity, role = pair[0], scope = pair[1] }
    }
  ]...)

  scope                = local.scopes[each.value.scope]
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.pipeline[each.value.identity].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "pipeline_assigns_roles" {
  for_each = local.scopes

  scope                = each.value
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.pipeline["apply"].principal_id
  principal_type       = "ServicePrincipal"
  condition            = local.role_limit
  condition_version    = "2.0"
}
