# Each region has its own identity, so neither depends on the other
resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = var.tags
}

resource "azurerm_log_analytics_workspace" "main" {
  name                = "log-${local.suffix}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
}

resource "azurerm_container_app_environment" "main" {
  name                       = "cae-${local.suffix}"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  infrastructure_subnet_id   = azurerm_subnet.app.id
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  zone_redundancy_enabled    = true
  public_network_access      = "Disabled" # Front Door comes in over a private link, nobody else does
  tags                       = var.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }

  lifecycle {
    ignore_changes = [infrastructure_resource_group_name] # Azure picks this name
  }
}

resource "azurerm_container_app" "main" {
  name                         = "ca-${local.suffix}"
  resource_group_name          = azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  ingress {
    external_enabled           = true # reachable from outside the environment, which only Front Door can enter
    target_port                = 8080
    allow_insecure_connections = false

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = 2 # also in the waiting region: starting from zero needs parts that may fail that day
    max_replicas = 10

    container {
      name   = "app"
      image  = var.container_image
      cpu    = 0.25
      memory = "0.5Gi"

      dynamic "env" {
        for_each = {
          REGION             = var.key
          READ_HOSTS         = "${var.server_names.own}.postgres.database.azure.com,${var.server_names.other}.postgres.database.azure.com"
          WRITE_HOST         = var.write_host
          IDENTITY_CLIENT_ID = azurerm_user_assigned_identity.app.client_id
          PGUSER             = azurerm_user_assigned_identity.app.name
          PGDATABASE         = "orders"
          PGSSLMODE          = "require"
        }
        content {
          name  = env.key
          value = env.value
        }
      }
    }
  }
}
