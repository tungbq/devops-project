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
  # Keep the state in a storage account outside the first region, so it is there when that region is not
}

provider "azurerm" {
  subscription_id = var.subscription_id
  features {}
}
