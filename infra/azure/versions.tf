terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
  }

  # State: bootstrap/azure.ps1 ile elle olusturulan storage account (README > Elle olusturulanlar).
  # Kimlik: yerelde Azure CLI, GitHub Actions'ta OIDC (ARM_USE_OIDC=true). Erisim anahtari kullanilmaz.
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "tfstateerkan333"
    container_name       = "tfstate"
    key                  = "azure.tfstate"
    use_azuread_auth     = true
  }
}
