# Kimlik bilgileri koda yazilmaz:
#   - GitHub Actions: aws-actions/configure-aws-credentials (OIDC, github-actions-role) + ARM_USE_OIDC=true
#   - Yerel: aws login --profile odev ($env:AWS_PROFILE='odev') + az login ($env:ARM_SUBSCRIPTION_ID)
provider "aws" {
  region = var.region

  default_tags {
    tags = {
      project    = "fotogaleri"
      managed_by = "terraform"
    }
  }
}

# Yalnizca Azure Key Vault'a cross-cloud secret yazmak icin
provider "azurerm" {
  resource_provider_registrations = "none"
  features {}
}

data "aws_caller_identity" "current" {}

# Azure stack'inin ciktilari: API adresi, SWA adresi, Key Vault, bucket adi
data "terraform_remote_state" "azure" {
  backend = "azurerm"
  config = {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "tfstateerkan333"
    container_name       = "tfstate"
    key                  = "azure.tfstate"
    use_azuread_auth     = true
  }
}

locals {
  azure = data.terraform_remote_state.azure.outputs
}
