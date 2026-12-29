resource "azurerm_user_assigned_identity" "cluster" {
  name                = "id-${var.name}-cluster"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
}

resource "azurerm_role_assignment" "cluster_uses_network" {
  scope                = azurerm_subnet.nodes.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

# Every pod can use the nodes' identity while the metadata address is open, so it may only pull images
resource "azurerm_user_assigned_identity" "nodes" {
  name                = "id-${var.name}-nodes"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
}

resource "azurerm_role_assignment" "nodes_pull_images" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.nodes.principal_id
}

resource "azurerm_role_assignment" "cluster_assigns_node_identity" {
  scope                = azurerm_user_assigned_identity.nodes.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

resource "azurerm_kubernetes_cluster" "main" {
  name                = "aks-${var.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  dns_prefix          = var.name
  kubernetes_version  = "1.36"

  # Security fixes arrive without anyone having to remember them
  automatic_upgrade_channel    = "patch"
  node_os_upgrade_channel      = "NodeImage"
  image_cleaner_enabled        = true # removes old images with known holes from the nodes
  image_cleaner_interval_hours = 168

  # People sign in with Microsoft Entra ID. There is no shared admin certificate to steal
  local_account_disabled = true
  run_command_enabled    = false # would let Azure permissions bypass the address list below
  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = true
    admin_group_object_ids = [var.admin_group_id]
  }
  api_server_access_profile {
    authorized_ip_ranges = var.admin_ip_ranges
  }

  # Enforces the network policies in ../k8s/protected
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
  }

  # Lets one Kubernetes service account use one Azure identity, instead of all pods sharing the node's
  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  default_node_pool {
    name                 = "system"
    vm_size              = "Standard_D2s_v6"
    os_sku               = "AzureLinux3"
    vnet_subnet_id       = azurerm_subnet.nodes.id
    auto_scaling_enabled = true
    min_count            = 2
    max_count            = 4

    upgrade_settings {
      max_surge = "10%"
    }
  }

  node_provisioning_profile {
    mode = "Manual" # the pool above grows and shrinks, Azure adds no other machine types
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  kubelet_identity {
    client_id                 = azurerm_user_assigned_identity.nodes.client_id
    object_id                 = azurerm_user_assigned_identity.nodes.principal_id
    user_assigned_identity_id = azurerm_user_assigned_identity.nodes.id
  }

  lifecycle {
    ignore_changes = [kubernetes_version] # patch upgrades happen in Azure
  }

  depends_on = [
    azurerm_role_assignment.cluster_assigns_node_identity,
    azurerm_role_assignment.cluster_uses_network,
  ]
}
