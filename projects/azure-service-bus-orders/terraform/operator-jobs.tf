# Started by hand: prepare the database, and look at the messages that were set aside
resource "azurerm_container_app_job" "operator" {
  for_each = var.container_image == null ? {} : {
    setup        = ["setup_database.py"]
    dead-letters = ["dead_letters.py", "list"]
  }

  name                         = "job-${var.name}-${each.key}"
  resource_group_name          = azurerm_resource_group.main.name
  location                     = azurerm_resource_group.main.location
  container_app_environment_id = azurerm_container_app_environment.main.id
  workload_profile_name        = "Consumption"
  replica_timeout_in_seconds   = 600
  tags                         = local.tags

  manual_trigger_config {}

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.main["operator"].id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.main["operator"].id
  }

  template {
    container {
      name    = each.key
      image   = var.container_image
      command = ["python"]
      args    = each.value
      cpu     = 0.25
      memory  = "0.5Gi"

      dynamic "env" {
        for_each = merge(local.settings.operator, {
          for name in ["shop", "worker"] : "${upper(name)}_IDENTITY" => azurerm_user_assigned_identity.main[name].principal_id
        })
        content {
          name  = env.key
          value = env.value
        }
      }
    }
  }

  depends_on = [
    azurerm_role_assignment.pull_images,
    azurerm_role_assignment.service_bus,
    azurerm_postgresql_flexible_server_active_directory_administrator.operator,
  ]
}
