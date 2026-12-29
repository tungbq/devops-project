resource "random_string" "unique" {
  length  = 6
  special = false
  upper   = false
}

# Terraform's memory of what it built. Microsoft's build agents have no fixed address, so it can be
# reached from the internet, but only with a Microsoft Entra sign-in and a role on the container.
resource "azurerm_storage_account" "state" {
  name                            = "st${var.name}state${random_string.unique.result}"
  resource_group_name             = azurerm_resource_group.state.name
  location                        = azurerm_resource_group.state.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
  tags                            = local.tags

  blob_properties {
    versioning_enabled = true # a broken state can be rolled back

    delete_retention_policy {
      days = 30
    }
  }
}

# The pipeline has no access to the state of bootstrap
resource "azurerm_storage_container" "state" {
  for_each = toset(["bootstrap", "landing-zone"])

  name               = each.value
  storage_account_id = azurerm_storage_account.state.id
}

resource "azurerm_role_assignment" "platform_team_state" {
  scope                = azurerm_storage_account.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azuread_group.main["platform"].object_id
  principal_type       = "Group"
}

resource "azurerm_role_assignment" "pipeline_state" {
  for_each = { plan = "Storage Blob Data Reader", apply = "Storage Blob Data Contributor" }

  scope                = azurerm_storage_container.state["landing-zone"].id
  role_definition_name = each.value
  principal_id         = azurerm_user_assigned_identity.pipeline[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# The pipeline is Contributor and could otherwise switch the storage keys on and read everything.
# It cannot remove a lock. Data can still be written.
resource "azurerm_management_lock" "state" {
  name       = "settings-are-fixed"
  scope      = azurerm_storage_account.state.id
  lock_level = "ReadOnly"
  notes      = "Settings change only through bootstrap"

  depends_on = [azurerm_storage_container.state, azurerm_role_assignment.platform_team_state, azurerm_role_assignment.pipeline_state]
}
