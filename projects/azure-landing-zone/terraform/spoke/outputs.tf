output "expected" {
  description = "What verify.sh compares with the real Azure"
  value = {
    team_group          = azurerm_resource_group.team.name
    network_group       = azurerm_resource_group.network.name
    network_name        = azurerm_virtual_network.main.name
    network_id          = azurerm_virtual_network.main.id
    workload_subnet_id  = azurerm_subnet.workload.id
    key_vault_name      = azurerm_key_vault.main.name
    key_vault_id        = azurerm_key_vault.main.id
    private_endpoint_id = azurerm_private_endpoint.key_vault.id
    app_principal_id    = azurerm_user_assigned_identity.app.principal_id
  }
}

# The rest is for the tests, which cannot look inside a module

output "network" {
  value = {
    subnets        = { workload = azurerm_subnet.workload, private_endpoints = azurerm_subnet.private_endpoints }
    with_routes    = keys(azurerm_subnet_route_table_association.main)
    with_rules     = keys(azurerm_subnet_network_security_group_association.main)
    rules          = azurerm_network_security_rule.main
    internet_route = azurerm_route.internet
    to_hub         = azurerm_virtual_network_peering.to_hub.remote_virtual_network_id
    from_hub       = azurerm_virtual_network_peering.from_hub.remote_virtual_network_id
  }
}

output "vault" {
  value = azurerm_key_vault.main
}

output "endpoint" {
  value = azurerm_private_endpoint.key_vault
}

output "dns_link" {
  value = azurerm_private_dns_zone_virtual_network_link.key_vault
}

output "groups" {
  value = { team = azurerm_resource_group.team, network = azurerm_resource_group.network }
}

output "access" {
  value = {
    app   = azurerm_role_assignment.app_reads_secrets
    team  = [azurerm_role_assignment.team_writes_secrets, azurerm_role_assignment.team_manages_its_group]
    audit = azurerm_monitor_diagnostic_setting.key_vault
  }
}
