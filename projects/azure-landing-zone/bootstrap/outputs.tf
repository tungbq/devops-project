output "repository" {
  description = "Push the code here, as a pull request"
  value       = azuredevops_git_repository.main.remote_url
}

output "state_account" {
  value = azurerm_storage_account.state.name
}

output "settings" {
  description = "Settings for the landing zone. The pipeline already has them, this is for working from your machine"
  value       = local.settings
}

output "backend" {
  description = "Moves this state to Azure: terraform output -raw backend > backend.tf && terraform init -migrate-state"
  value       = <<-EOT
    terraform {
      backend "azurerm" {
        storage_account_name = "${azurerm_storage_account.state.name}"
        container_name       = "bootstrap"
        key                  = "bootstrap.tfstate"
        use_azuread_auth     = true
      }
    }
  EOT
}
