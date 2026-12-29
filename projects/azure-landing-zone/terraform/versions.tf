terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # pipeline/run.sh passes the storage account that bootstrap created
  backend "azurerm" {
    container_name   = "landing-zone"
    key              = "landing-zone.tfstate"
    use_azuread_auth = true # no storage key
  }
}

# Shared things: hub network, DNS, logs
provider "azurerm" {
  subscription_id = var.platform_subscription_id
  features {}
}

# The spokes. In a single-subscription trial this is the same subscription
provider "azurerm" {
  alias           = "workload"
  subscription_id = local.workload_subscription_id
  features {}
}
