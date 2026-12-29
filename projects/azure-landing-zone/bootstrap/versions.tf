terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
    }
    azuredevops = {
      source  = "microsoft/azuredevops"
      version = "~> 1.16"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
  # Starts with a local state file. The output "backend" then moves it to Azure, see docs/runbook.md
}

# A new subscription refuses services that were never registered. Doing it here
# means that the pipeline does not need the right to
locals {
  services = [
    "Microsoft.Compute", "Microsoft.Consumption", "Microsoft.Insights", "Microsoft.KeyVault", "Microsoft.ManagedIdentity",
    "Microsoft.Network", "Microsoft.OperationalInsights", "Microsoft.PolicyInsights", "Microsoft.Storage",
  ]
}

provider "azurerm" {
  subscription_id                = var.platform_subscription_id
  resource_providers_to_register = local.services

  features {
    storage {
      data_plane_available = false # nobody can read the state storage yet when it is created
    }
  }
}

provider "azurerm" {
  alias                          = "workload"
  subscription_id                = local.workload_subscription_id
  resource_providers_to_register = local.services
  features {}
}

provider "azuread" {
  tenant_id = data.azurerm_client_config.current.tenant_id
}

# Signs in as you, through the Azure CLI. No access token needed
provider "azuredevops" {
  org_service_url = var.azure_devops_url
}
