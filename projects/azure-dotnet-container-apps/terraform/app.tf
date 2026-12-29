resource "azurerm_container_app_environment" "main" {
  name                       = "cae-${local.suffix}"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  infrastructure_subnet_id   = azurerm_subnet.app.id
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

resource "azurerm_container_app" "main" {
  count = var.container_image == null ? 0 : 1

  name                         = "ca-${local.suffix}"
  resource_group_name          = azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  revision_mode                = "Multiple" # old and new run side by side during a release
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.app.id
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
    min_replicas = local.production ? 2 : 0 # an unused staging stops, and its database then pauses
    max_replicas = var.max_replicas

    container {
      name   = "app"
      image  = var.container_image
      cpu    = 0.5
      memory = "1Gi"

      env {
        name = "ConnectionStrings__Orders"
        value = join(";", [
          "Server=tcp:${azurerm_mssql_server.main.fully_qualified_domain_name},1433",
          "Database=${azurerm_mssql_database.main.name}",
          "Authentication=Active Directory Managed Identity",
          "User Id=${azurerm_user_assigned_identity.app.client_id}",
          "Encrypt=True",
        ])
      }
      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = azurerm_application_insights.main.connection_string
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

  lifecycle {
    # release.sh decides which version runs and who sees it
    ignore_changes = [
      ingress[0].traffic_weight,
      template[0].container[0].env,
      template[0].container[0].image,
      template[0].revision_suffix,
    ]
  }

  depends_on = [azurerm_role_assignment.app_pulls_images]
}
