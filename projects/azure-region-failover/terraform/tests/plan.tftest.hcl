# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  source          = "./tests/mocks"
  override_during = plan
}

variables {
  subscription_id      = "00000000-0000-0000-0000-000000000000"
  alert_email          = "team@example.com"
  container_image      = "ghcr.io/example/orders:1"
  database_admin_group = { name = "database-admins", object_id = "00000000-0000-0000-0000-000000000000", tenant_id = "00000000-0000-0000-0000-000000000000" }
}

run "two_regions_with_a_way_between_them" {
  command = plan

  assert {
    condition     = module.region_a.location == "northeurope" && module.region_b.location == "westeurope"
    error_message = "the app and the database must exist in two different regions"
  }
  assert {
    condition     = azurerm_virtual_network_peering.a_to_b.virtual_network_name == "vnet-orders-a" && azurerm_virtual_network_peering.b_to_a.virtual_network_name == "vnet-orders-b"
    error_message = "the networks must be connected in both directions"
  }
  assert {
    condition     = azurerm_resource_group.global.location == "westeurope"
    error_message = "what both regions share must stay changeable when region a fails"
  }
  assert {
    condition     = module.region_b.copy_of == module.region_a.server_id
    error_message = "the database in region b must be a copy of the one in region a"
  }
  assert {
    condition     = azurerm_postgresql_flexible_server_virtual_endpoint.main.type == "ReadWrite"
    error_message = "writing needs one name that follows the promotion"
  }
}

run "refuses_one_region_twice" {
  command = plan

  variables {
    locations = { a = "westeurope", b = "West Europe" }
  }

  expect_failures = [var.locations]
}

run "refuses_a_size_that_cannot_have_a_copy" {
  command = plan

  variables {
    database_size = "B_Standard_B2s"
  }

  expect_failures = [var.database_size]
}

run "front_door_checks_both_regions_and_reaches_them_privately" {
  command = plan

  assert {
    condition     = azurerm_cdn_frontdoor_profile.main.sku_name == "Premium_AzureFrontDoor"
    error_message = "only the Premium tier supports private links"
  }
  assert {
    condition = alltrue([
      for origin in azurerm_cdn_frontdoor_origin.region :
      origin.private_link[0].target_type == "managedEnvironments" && origin.certificate_name_check_enabled
    ])
    error_message = "Front Door must reach both regions over a private link"
  }
  assert {
    condition     = azurerm_cdn_frontdoor_origin.region["a"].priority < azurerm_cdn_frontdoor_origin.region["b"].priority
    error_message = "visitors belong in region a while it works"
  }
  assert {
    condition     = azurerm_cdn_frontdoor_origin_group.app.health_probe[0].path == "/health" && azurerm_cdn_frontdoor_origin_group.app.health_probe[0].interval_in_seconds <= 30
    error_message = "Front Door must ask the app itself, at least every 30 seconds"
  }
  assert {
    condition     = azurerm_cdn_frontdoor_route.main.https_redirect_enabled && azurerm_cdn_frontdoor_route.main.forwarding_protocol == "HttpsOnly"
    error_message = "traffic must be encrypted on the whole way"
  }
}

run "someone_is_told" {
  command = plan

  assert {
    condition     = azurerm_monitor_metric_alert.region_down.criteria[0].metric_name == "OriginHealthPercentage" && length(azurerm_monitor_metric_alert.region_down.action) == 1
    error_message = "a failing region must send an alert"
  }
  assert {
    condition     = length(azurerm_monitor_metric_alert.copy_behind) == 2
    error_message = "either server can be the copy, so both need the alert"
  }
}
