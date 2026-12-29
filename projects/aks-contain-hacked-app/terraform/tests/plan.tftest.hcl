# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  override_during = plan

  # The provider checks the format of the IDs it is given
  mock_data "azurerm_client_config" {
    defaults = { tenant_id = "00000000-0000-0000-0000-000000000000" }
  }
  mock_resource "azurerm_container_registry" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerRegistry/registries/cr" }
  }
  mock_resource "azurerm_virtual_network" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet" }
  }
  mock_resource "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/subnet" }
  }
  mock_resource "azurerm_private_dns_zone" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/example.com" }
  }
  mock_resource "azurerm_key_vault" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.KeyVault/vaults/kv" }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id"
      client_id    = "33333333-3333-3333-3333-333333333333"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }
  mock_resource "azurerm_kubernetes_cluster" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerService/managedClusters/aks"
      oidc_issuer_url = "https://example.com/issuer/"
    }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  admin_group_id  = "11111111-1111-1111-1111-111111111111"
  admin_ip_ranges = ["203.0.113.0/24"]
}

run "network_policies_are_enforced" {
  command = plan

  assert {
    condition     = azurerm_kubernetes_cluster.main.network_profile[0].network_policy == "cilium" && azurerm_kubernetes_cluster.main.network_profile[0].network_data_plane == "cilium"
    error_message = "without a policy engine, Kubernetes accepts network policies and ignores them"
  }
}

run "only_known_people_from_known_places_reach_the_cluster" {
  command = plan

  assert {
    condition     = azurerm_kubernetes_cluster.main.local_account_disabled && azurerm_kubernetes_cluster.main.azure_active_directory_role_based_access_control[0].azure_rbac_enabled
    error_message = "everyone must sign in with Microsoft Entra ID"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.main.api_server_access_profile[0].authorized_ip_ranges == toset(["203.0.113.0/24"]) && !azurerm_kubernetes_cluster.main.run_command_enabled
    error_message = "the Kubernetes API must only answer the given addresses, without a way around"
  }
}

run "security_fixes_arrive_by_themselves" {
  command = plan

  assert {
    condition     = azurerm_kubernetes_cluster.main.automatic_upgrade_channel == "patch" && azurerm_kubernetes_cluster.main.node_os_upgrade_channel == "NodeImage"
    error_message = "Kubernetes and the nodes must be patched automatically"
  }
}

run "the_app_has_its_own_small_identity" {
  command = plan

  assert {
    condition     = azurerm_kubernetes_cluster.main.oidc_issuer_enabled && azurerm_federated_identity_credential.app.subject == "system:serviceaccount:shop:shop"
    error_message = "only the shop's service account may use the shop's identity"
  }
  assert {
    condition     = azurerm_role_assignment.app_reads_secrets.role_definition_name == "Key Vault Secrets User" && azurerm_role_assignment.app_reads_secrets.scope == azurerm_key_vault.main.id
    error_message = "the app may read secrets from its own vault, not change them"
  }
  assert {
    condition     = azurerm_role_assignment.nodes_pull_images.role_definition_name == "AcrPull" && azurerm_container_registry.main.admin_enabled == false
    error_message = "the nodes may only pull images"
  }
}

run "the_vault_is_closed" {
  command = plan

  assert {
    condition     = azurerm_key_vault.main.network_acls[0].default_action == "Deny" && azurerm_key_vault.main.network_acls[0].bypass == "None" && azurerm_key_vault.main.rbac_authorization_enabled
    error_message = "the vault must refuse unknown networks and use Azure roles"
  }
}

run "refuses_to_open_the_cluster_to_everyone" {
  command = plan

  variables {
    admin_ip_ranges = ["0.0.0.0/0"]
  }

  expect_failures = [var.admin_ip_ranges]
}

run "refuses_an_empty_address_list" {
  command = plan

  variables {
    admin_ip_ranges = []
  }

  expect_failures = [var.admin_ip_ranges]
}
