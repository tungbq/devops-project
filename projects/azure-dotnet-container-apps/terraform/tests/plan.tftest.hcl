# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  override_during = plan

  # The provider checks the format of the IDs it is given
  mock_resource "azurerm_container_registry" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerRegistry/registries/cr"
      login_server = "example.azurecr.io"
    }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id"
      client_id    = "11111111-1111-1111-1111-111111111111"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }
  mock_resource "azurerm_virtual_network" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet"
    }
  }
  mock_resource "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/subnet"
    }
  }
  mock_resource "azurerm_private_dns_zone" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/example.com"
    }
  }
  mock_resource "azurerm_mssql_server" {
    defaults = {
      id                          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Sql/servers/sql"
      fully_qualified_domain_name = "sql.database.windows.net"
    }
  }
  mock_resource "azurerm_mssql_database" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Sql/servers/sql/databases/orders"
    }
  }
  mock_resource "azurerm_container_app_environment" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.App/managedEnvironments/cae"
    }
  }
  mock_resource "azurerm_container_app" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.App/containerApps/ca"
    }
  }
  mock_resource "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/log"
    }
  }
  mock_resource "azurerm_application_insights" {
    defaults = {
      id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/components/appi"
      connection_string = "InstrumentationKey=example"
    }
  }
  mock_resource "azurerm_monitor_action_group" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/actionGroups/ag"
    }
  }
}

variables {
  subscription_id      = "00000000-0000-0000-0000-000000000000"
  alert_email          = "team@example.com"
  container_image      = "example.azurecr.io/orders:1"
  database_admin_group = { name = "sql-admins", object_id = "00000000-0000-0000-0000-000000000000" }
}

run "database_is_private_and_has_no_password" {
  command = plan

  assert {
    condition     = azurerm_mssql_server.main.public_network_access_enabled == false && length(azurerm_mssql_firewall_rule.move) == 0
    error_message = "the database must not be reachable from the internet"
  }
  assert {
    condition     = azurerm_mssql_server.main.azuread_administrator[0].azuread_authentication_only
    error_message = "password logins must be off"
  }
  assert {
    condition = alltrue([
      for e in azurerm_container_app.main[0].template[0].container[0].env : !strcontains(lower(coalesce(e.value, "-")), "password")
    ])
    error_message = "the app must sign in with its identity, not a password"
  }
  assert {
    condition     = azurerm_container_registry.main.admin_enabled == false
    error_message = "the registry must not have a shared password"
  }
}

run "staging_can_stop_when_idle" {
  command = plan

  assert {
    condition     = azurerm_container_app.main[0].template[0].min_replicas == 0 && azurerm_mssql_database.main.auto_pause_delay_in_minutes == 60
    error_message = "staging should cost little when nobody uses it"
  }
}

run "production_is_redundant_and_protected" {
  command = plan

  variables {
    environment = "production"
  }

  assert {
    condition     = azurerm_container_app.main[0].template[0].min_replicas >= 2 && azurerm_container_app_environment.main.zone_redundancy_enabled
    error_message = "production needs at least two copies of the app, spread over zones"
  }
  assert {
    condition     = azurerm_mssql_database.main.zone_redundant && length(azurerm_management_lock.production) == 1
    error_message = "the production database needs zone redundancy and a delete lock"
  }
  assert {
    condition     = azurerm_mssql_database.main.short_term_retention_policy[0].retention_days >= 14
    error_message = "production needs at least two weeks of restore points"
  }
}

run "move_opens_the_database_to_one_address" {
  command = plan

  variables {
    database_move_ip = "203.0.113.10"
  }

  assert {
    condition     = azurerm_mssql_firewall_rule.move[0].start_ip_address == "203.0.113.10" && azurerm_mssql_firewall_rule.move[0].end_ip_address == "203.0.113.10"
    error_message = "only the given address may connect"
  }
}

run "refuses_to_open_the_database_to_all_of_azure" {
  command = plan

  variables {
    database_move_ip = "0.0.0.0"
  }

  expect_failures = [var.database_move_ip]
}

run "first_apply_works_before_an_image_exists" {
  command = plan

  variables {
    container_image = null
  }

  assert {
    condition     = length(azurerm_container_app.main) == 0 && output.app_url == null
    error_message = "without an image, only the registry and the rest should be created"
  }
}
