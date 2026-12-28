output "sign_in" {
  value = "az aks get-credentials --resource-group ${azurerm_resource_group.main.name} --name ${azurerm_kubernetes_cluster.main.name}"
}

output "registry" {
  value = azurerm_container_registry.main.login_server
}

output "values_for_secret_provider" {
  description = "Goes into ../k8s/aks/secret-provider.yaml"
  value = {
    clientID     = azurerm_user_assigned_identity.app.client_id
    keyvaultName = azurerm_key_vault.main.name
    tenantId     = azurerm_key_vault.main.tenant_id
  }
}
