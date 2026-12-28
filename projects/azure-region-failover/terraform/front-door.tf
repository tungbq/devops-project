resource "azurerm_cdn_frontdoor_profile" "main" {
  name                = "afd-${var.name}"
  resource_group_name = azurerm_resource_group.global.name
  sku_name            = "Premium_AzureFrontDoor" # only Premium reaches the apps over a private link
  tags                = local.tags
}

resource "azurerm_cdn_frontdoor_endpoint" "main" {
  name                     = "${var.name}-${random_string.unique.result}"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.main.id
  tags                     = local.tags
}

resource "azurerm_cdn_frontdoor_origin_group" "app" {
  name                     = "app"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.main.id
  session_affinity_enabled = false

  # A region is out after two failed checks of its last four
  load_balancing {
    sample_size                 = 4
    successful_samples_required = 3
  }

  # Every Front Door location checks on its own, so a shorter interval means many more requests
  health_probe {
    path                = "/health"
    protocol            = "Https"
    request_type        = "GET"
    interval_in_seconds = 30
  }
}

resource "azurerm_cdn_frontdoor_origin" "region" {
  for_each = { a = module.region_a, b = module.region_b }

  name                           = "region-${each.key}"
  cdn_frontdoor_origin_group_id  = azurerm_cdn_frontdoor_origin_group.app.id
  host_name                      = each.value.app_host
  origin_host_header             = each.value.app_host
  certificate_name_check_enabled = true
  priority                       = each.key == "a" ? 1 : 2 # region b gets visitors only when region a fails
  enabled                        = true

  private_link {
    location               = each.value.location
    private_link_target_id = each.value.environment_id
    target_type            = "managedEnvironments"
    request_message        = "Front Door for ${var.name}"
  }

  lifecycle {
    ignore_changes = [enabled] # failover.sh keeps visitors out of a region with old data
  }
}

resource "azurerm_cdn_frontdoor_route" "main" {
  name                          = "app"
  cdn_frontdoor_endpoint_id     = azurerm_cdn_frontdoor_endpoint.main.id
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.app.id
  cdn_frontdoor_origin_ids      = [for origin in azurerm_cdn_frontdoor_origin.region : origin.id]
  patterns_to_match             = ["/*"]
  supported_protocols           = ["Http", "Https"]
  https_redirect_enabled        = true
  forwarding_protocol           = "HttpsOnly"
}
