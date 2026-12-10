# Secrets: Key Vault (RBAC modu). Icindeki secret'lari AWS stack'i yazar:
#   aws-presigner-access-key-id / aws-presigner-secret-access-key : S3 presign icin IAM kullanicisi
#   lambda-callback-secret                                        : Lambda -> API callback ortak sirri
# Function App bunlari Key Vault reference ile okur; app settings'te duz deger yoktur.
resource "azurerm_key_vault" "main" {
  name                       = "kv-${local.name}"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = var.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
  tags                       = local.tags
}

# Terraform'u calistiran kimlik (GitHub Actions) secret yazabilsin
resource "azurerm_role_assignment" "kv_deployer" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Function App secret'lari yalnizca okuyabilir
resource "azurerm_role_assignment" "kv_api" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_function_app_flex_consumption.api.identity[0].principal_id
}

# RBAC atamalarinin yayilmasi birkac dakika surebilir; AWS stack hemen ardindan secret yazar.
resource "time_sleep" "kv_rbac" {
  depends_on      = [azurerm_role_assignment.kv_deployer]
  create_duration = "90s"
}

locals {
  kv_secret_names = {
    aws_access_key_id     = "aws-presigner-access-key-id"
    aws_secret_access_key = "aws-presigner-secret-access-key"
    callback_secret       = "lambda-callback-secret"
  }
}
