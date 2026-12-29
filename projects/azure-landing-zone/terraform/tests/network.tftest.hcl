# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  source          = "../test/mocks/azurerm"
  override_during = plan
}
mock_provider "azurerm" {
  alias           = "workload"
  source          = "../test/mocks/azurerm"
  override_during = plan
}

# Different IDs, to see that every connection leads to the right network
override_resource {
  target          = azurerm_virtual_network.hub
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-00000000000a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/hub" }
}
override_resource {
  target          = module.spoke["app"].azurerm_virtual_network.main
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-00000000000b/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/app" }
}
override_resource {
  target          = module.spoke["data"].azurerm_virtual_network.main
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-00000000000b/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/data" }
}

variables {
  name                     = "lz"
  location                 = "southeastasia"
  platform_subscription_id = "00000000-0000-0000-0000-00000000000a"
  workload_subscription_id = "00000000-0000-0000-0000-00000000000b"
  state_resource_group_id  = "/subscriptions/00000000-0000-0000-0000-00000000000a/resourceGroups/rg-lz-state"
  alert_email              = "team@example.com"
  pipeline_principal_ids   = { plan = "11111111-0000-0000-0000-000000000001", apply = "11111111-0000-0000-0000-000000000002" }
  group_ids = {
    platform = "44444444-0000-0000-0000-000000000001"
    security = "44444444-0000-0000-0000-000000000002"
    teams    = { app = "44444444-0000-0000-0000-000000000003", data = "44444444-0000-0000-0000-000000000004" }
  }
  spokes = {
    app  = { address_space = "10.10.4.0/22" }
    data = { address_space = "10.10.8.0/22", purge_protection = true }
  }
}

run "spokes_have_no_way_to_the_internet" {
  command = plan

  assert {
    condition     = alltrue([for s in module.spoke : s.network.internet_route.address_prefix == "0.0.0.0/0" && s.network.internet_route.next_hop_type == "None"])
    error_message = "traffic to the internet must be dropped"
  }
  assert {
    condition     = alltrue(flatten([for s in module.spoke : [for subnet in s.network.subnets : subnet.default_outbound_access_enabled == false]]))
    error_message = "Azure's hidden way out must be closed in every subnet"
  }
  assert {
    condition     = alltrue([for s in module.spoke : length(s.network.with_routes) == length(s.network.subnets) && length(s.network.with_rules) == length(s.network.subnets)])
    error_message = "every subnet needs the route table and network rules"
  }
  assert {
    condition = alltrue(flatten([for s in module.spoke : [
      for path in ["workload/Inbound", "workload/Outbound", "private_endpoints/Inbound"] : anytrue([
        for key, rule in s.network.rules : startswith(key, split("/", path)[0]) && rule.direction == split("/", path)[1]
        && rule.priority == 4096 && rule.access == "Deny" && rule.source_address_prefix == "*" && rule.destination_address_prefix == "*"
      ])
    ]]))
    error_message = "what no rule allows must be denied"
  }
  assert {
    condition = alltrue(flatten([for s in module.spoke : [
      for rule in s.network.rules : rule.source_address_prefixes != null && alltrue([
        for range in concat(tolist(rule.source_address_prefixes), tolist(coalesce(rule.destination_address_prefixes, []))) : startswith(range, "10.10.")
      ]) if rule.access == "Allow"
    ]]))
    error_message = "allowed traffic must name our own address ranges, never a tag or the internet"
  }
}

run "hub_and_spokes_are_connected_both_ways" {
  command = plan

  assert {
    condition     = alltrue([for s in module.spoke : endswith(s.network.to_hub, "/virtualNetworks/hub")])
    error_message = "every spoke must lead to the hub"
  }
  assert {
    condition     = alltrue([for name, s in module.spoke : endswith(s.network.from_hub, "/virtualNetworks/${name}")])
    error_message = "the hub must lead back to every spoke"
  }
}

run "vaults_are_private" {
  command = plan

  assert {
    condition     = alltrue([for s in module.spoke : s.vault.public_network_access_enabled == false && s.vault.network_acls[0].default_action == "Deny"])
    error_message = "a key vault must not be reachable from the internet"
  }
  assert {
    condition     = alltrue([for s in module.spoke : s.vault.rbac_authorization_enabled])
    error_message = "access to secrets must go through Azure roles, not through a separate list"
  }
  assert {
    condition     = alltrue([for s in module.spoke : contains(s.endpoint.private_service_connection[0].subresource_names, "vault") && s.endpoint.subnet_id == s.network.subnets["private_endpoints"].id])
    error_message = "every key vault needs a private endpoint in the subnet for endpoints"
  }
  assert {
    condition     = alltrue([for s in module.spoke : s.network.subnets["private_endpoints"].private_endpoint_network_policies == "Enabled"])
    error_message = "network rules must apply to private endpoints"
  }
  assert {
    condition     = module.spoke["data"].vault.purge_protection_enabled && !module.spoke["app"].vault.purge_protection_enabled
    error_message = "purge protection must follow the setting of the spoke"
  }
}

run "names_lead_to_the_private_address" {
  command = plan

  assert {
    condition     = azurerm_private_dns_zone.key_vault.name == "privatelink.vaultcore.azure.net"
    error_message = "key vaults only work with this zone name"
  }
  assert {
    condition     = alltrue([for s in module.spoke : try(contains(s.endpoint.private_dns_zone_group[0].private_dns_zone_ids, azurerm_private_dns_zone.key_vault.id), false)])
    error_message = "the private endpoint must write its address into the zone"
  }
  assert {
    condition     = alltrue([for name, s in module.spoke : endswith(try(s.dns_link.virtual_network_id, ""), "/virtualNetworks/${name}")])
    error_message = "every spoke must be linked to the DNS zone"
  }
  assert {
    condition     = endswith(azurerm_private_dns_zone_virtual_network_link.hub.virtual_network_id, "/virtualNetworks/hub")
    error_message = "the hub must be linked to the DNS zone"
  }
}

run "a_firewall_becomes_the_only_way_out" {
  command = plan

  variables {
    firewall_private_ip = "10.10.1.4"
  }

  assert {
    condition     = alltrue([for s in module.spoke : s.network.internet_route.next_hop_type == "VirtualAppliance" && s.network.internet_route.next_hop_in_ip_address == "10.10.1.4"])
    error_message = "with a firewall, all internet traffic must go through it"
  }
}

run "refuses_overlapping_networks" {
  command = plan

  variables {
    spokes = { app = { address_space = "10.10.0.0/22" } }
  }

  expect_failures = [var.spokes]
}

run "refuses_a_spoke_without_a_team" {
  command = plan

  variables {
    spokes = { shop = { address_space = "10.10.4.0/22" } }
  }

  expect_failures = [var.spokes]
}
