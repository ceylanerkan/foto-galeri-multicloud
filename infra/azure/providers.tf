# Kimlik bilgileri koda yazilmaz:
#   - GitHub Actions: ARM_USE_OIDC=true + ARM_CLIENT_ID / ARM_TENANT_ID / ARM_SUBSCRIPTION_ID (repo Variables)
#   - Yerel: az login + $env:ARM_SUBSCRIPTION_ID
provider "azurerm" {
  # Bootstrap'ta kaydedilen saglayicilar; Terraform burada da kayitli oldugunu garanti eder.
  resource_provider_registrations = "none"
  resource_providers_to_register = [
    "Microsoft.DocumentDB",
    "Microsoft.Insights",
    "Microsoft.KeyVault",
    "Microsoft.OperationalInsights",
    "Microsoft.Storage",
    "Microsoft.Web",
  ]

  # Storage account'larda shared key kapali; veri duzlemi islemleri Entra ID ile yapilir.
  storage_use_azuread = true

  features {
    key_vault {
      # Odev ortami: destroy sonrasi ayni adla yeniden kurulabilsin
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}

provider "azuread" {}

# Yalnizca Function App icin (functions.tf); kimlik bilgilerini azurerm ile ayni ortamdan alir
provider "azapi" {}
