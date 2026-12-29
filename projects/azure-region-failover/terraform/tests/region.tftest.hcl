# Looks inside the part that is built once per region
mock_provider "azurerm" {
  source          = "./tests/mocks"
  override_during = plan
}

variables {
  key                 = "b"
  name                = "orders"
  location            = "westeurope"
  address_space       = "10.41.0.0/16"
  container_image     = "ghcr.io/example/orders:1"
  database_size       = "GP_Standard_D2ds_v5"
  server_names        = { own = "pg-orders-b", other = "pg-orders-a" }
  write_host          = "pg-orders-main.writer.postgres.database.azure.com"
  tenant_id           = "00000000-0000-0000-0000-000000000000"
  tags                = {}
  copy_of             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.DBforPostgreSQL/flexibleServers/pg-orders-a"
  private_dns_zone_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/privatelink.postgres.database.azure.com"
}

run "the_first_region_accepts_writes" {
  command = plan
  module {
    source = "./region"
  }

  variables {
    copy_of = null
  }

  assert {
    condition     = azurerm_postgresql_flexible_server.main.create_mode == "Default"
    error_message = "without a server to copy, this must be a normal server"
  }
}

run "the_second_region_copies" {
  command = plan
  module {
    source = "./region"
  }

  assert {
    condition     = azurerm_postgresql_flexible_server.main.create_mode == "Replica" && azurerm_postgresql_flexible_server.main.source_server_id == var.copy_of
    error_message = "the second server must be a copy of the first"
  }
}

run "nobody_reaches_the_database_from_the_internet" {
  command = plan
  module {
    source = "./region"
  }

  assert {
    condition     = azurerm_postgresql_flexible_server.main.public_network_access_enabled == false
    error_message = "the database must not be reachable from the internet"
  }
  assert {
    condition     = azurerm_postgresql_flexible_server.main.authentication[0].password_auth_enabled == false
    error_message = "password logins must be off"
  }
}

run "the_app_is_reachable_only_through_front_door" {
  command = plan
  module {
    source = "./region"
  }

  assert {
    condition     = azurerm_container_app_environment.main.public_network_access == "Disabled"
    error_message = "the app must not be reachable around Front Door"
  }
  assert {
    condition     = azurerm_container_app.main.ingress[0].allow_insecure_connections == false
    error_message = "plain HTTP must not be accepted"
  }
}

run "the_app_is_ready_to_take_over" {
  command = plan
  module {
    source = "./region"
  }

  assert {
    condition     = azurerm_container_app.main.template[0].min_replicas >= 2
    error_message = "the waiting region must already run"
  }
  assert {
    condition = {
      for e in azurerm_container_app.main.template[0].container[0].env : e.name => e.value
    }["READ_HOSTS"] == "pg-orders-b.postgres.database.azure.com,pg-orders-a.postgres.database.azure.com"
    error_message = "the app must read from the database in its own region first"
  }
  assert {
    condition = {
      for e in azurerm_container_app.main.template[0].container[0].env : e.name => e.value
    }["WRITE_HOST"] == var.write_host
    error_message = "the app must write through the name that follows the promotion"
  }
}
