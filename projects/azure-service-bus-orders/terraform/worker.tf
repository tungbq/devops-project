resource "azurerm_container_app" "worker" {
  count = var.container_image == null ? 0 : 1

  name                         = "ca-${local.suffix}-worker"
  resource_group_name          = azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [for name in ["worker", "scaler"] : azurerm_user_assigned_identity.main[name].id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.main["worker"].id
  }

  template {
    min_replicas = 0 # an empty queue costs no computing time
    max_replicas = var.max_workers

    container {
      name    = "worker"
      image   = var.container_image
      command = ["python", "worker.py"]
      cpu     = 0.25
      memory  = "0.5Gi"

      dynamic "env" {
        for_each = merge(local.settings.worker, { INVOICE_URL = var.invoice_url })
        content {
          name  = env.key
          value = env.value
        }
      }
    }

    custom_scale_rule {
      name             = "queue-length"
      custom_rule_type = "azure-servicebus"
      identity_id      = azurerm_user_assigned_identity.main["scaler"].id
      metadata = {
        namespace    = azurerm_servicebus_namespace.main.name
        queueName    = azurerm_servicebus_queue.orders.name
        messageCount = "20" # one more worker for every 20 waiting messages
      }
    }
  }

  depends_on = [azurerm_role_assignment.pull_images, azurerm_role_assignment.service_bus, azurerm_role_assignment.scaler]
}
