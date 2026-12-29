# The apps of this team run as this identity. There is no password to store or rotate
resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${var.name}"
  resource_group_name = azurerm_resource_group.team.name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_role_assignment" "app_reads_secrets" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "team_writes_secrets" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = var.team_group_id
  principal_type       = "Group"
}

# Free to work in their own group. The policies still apply to them
resource "azurerm_role_assignment" "team_manages_its_group" {
  scope                = azurerm_resource_group.team.id
  role_definition_name = "Contributor"
  principal_id         = var.team_group_id
  principal_type       = "Group"
}
