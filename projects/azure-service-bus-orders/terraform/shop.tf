resource "azurerm_container_app_environment" "main" {
  name                       = "cae-${local.suffix}"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  infrastructure_subnet_id   = azurerm_subnet.main["app"].id
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  zone_redundancy_enabled    = local.production
  tags                       = local.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }

  lifecycle {
    ignore_changes = [infrastructure_resource_group_name] # Azure picks this name
  }
}

locals {
  # The database user has the name of the role, not of the identity. "verify-full" checks the server's certificate
  database_user = {
    shop     = "shop"
    worker   = "worker"
    operator = azurerm_user_assigned_identity.main["operator"].name
  }
  settings = {
    for name, user in local.database_user : name => {
      AZURE_CLIENT_ID       = azurerm_user_assigned_identity.main[name].client_id
      SERVICE_BUS_NAMESPACE = "${azurerm_servicebus_namespace.main.name}.servicebus.windows.net"
      DATABASE_URL          = "postgresql://${user}@${azurerm_postgresql_flexible_server.main.fqdn}/${azurerm_postgresql_flexible_server_database.orders.name}?sslmode=verify-full&sslrootcert=/etc/ssl/certs/ca-certificates.crt"
    }
  }
}

resource "azurerm_container_app" "shop" {
  count = var.container_image == null ? 0 : 1

  name                         = "ca-${local.suffix}"
  resource_group_name          = azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.main["shop"].id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.main["shop"].id
  }

  ingress {
    external_enabled           = true
    target_port                = 8080
    allow_insecure_connections = false # plain HTTP is redirected to HTTPS

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = local.production ? 2 : 1 # never 0: the shop also sends saved orders to the queue
    max_replicas = 5

    container {
      name   = "shop"
      image  = var.container_image
      cpu    = 0.5
      memory = "1Gi"

      dynamic "env" {
        for_each = local.settings.shop
        content {
          name  = env.key
          value = env.value
        }
      }

      liveness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/health/live"
      }
      readiness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/health/ready"
        timeout   = 5
      }
    }

    http_scale_rule {
      name                = "requests"
      concurrent_requests = "50"
    }
  }

  depends_on = [azurerm_role_assignment.pull_images, azurerm_role_assignment.service_bus]
}
