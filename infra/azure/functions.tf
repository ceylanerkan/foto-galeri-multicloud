# Backend API: Azure Functions, Flex Consumption (serverless, sifira olceklenir).
# Tum baglantilar managed identity ile: storage, Cosmos DB ve Key Vault icin anahtar/sifre yok.

resource "azurerm_storage_account" "func" {
  name                            = "st${var.project}${local.suffix}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  tags                            = local.tags
}

# Flex Consumption kod paketini bu container'dan calistirir
resource "azurerm_storage_container" "deploy" {
  name                  = "app-package"
  storage_account_id    = azurerm_storage_account.func.id
  container_access_type = "private"
}

resource "azurerm_service_plan" "api" {
  name                = "asp-${local.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  os_type             = "Linux"
  sku_name            = "FC1"
  tags                = local.tags
}

resource "azurerm_function_app_flex_consumption" "api" {
  name                = "func-${local.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  service_plan_id     = azurerm_service_plan.api.id

  storage_container_type      = "blobContainer"
  storage_container_endpoint  = "${azurerm_storage_account.func.primary_blob_endpoint}${azurerm_storage_container.deploy.name}"
  storage_authentication_type = "SystemAssignedIdentity"

  runtime_name           = "node"
  runtime_version        = "22"
  instance_memory_in_mb  = 512
  maximum_instance_count = 40

  https_only                                     = true
  webdeploy_publish_basic_authentication_enabled = false

  identity {
    type = "SystemAssigned"
  }

  site_config {
    minimum_tls_version                    = "1.2"
    application_insights_connection_string = azurerm_application_insights.main.connection_string

    cors {
      allowed_origins = [local.web_origin, var.local_dev_origin]
    }
  }

  app_settings = {
    # Host storage'a managed identity ile baglan (connection string yok)
    AzureWebJobsStorage__accountName = azurerm_storage_account.func.name

    # Entra ID token dogrulamasi
    ENTRA_TENANT_ID = data.azurerm_client_config.current.tenant_id
    API_CLIENT_ID   = azuread_application.api.client_id
    API_SCOPE       = "access_as_user"

    # Cosmos DB (managed identity)
    COSMOS_ENDPOINT  = azurerm_cosmosdb_account.main.endpoint
    COSMOS_DATABASE  = azurerm_cosmosdb_sql_database.main.name
    COSMOS_CONTAINER = azurerm_cosmosdb_sql_container.photos.name

    # AWS S3 (presigned URL'ler)
    S3_BUCKET = local.photos_bucket_name
    S3_REGION = var.aws_region

    # Secret'lar: Key Vault reference; degerleri AWS stack'i Key Vault'a yazar
    AWS_ACCESS_KEY_ID     = "@Microsoft.KeyVault(VaultName=${azurerm_key_vault.main.name};SecretName=${local.kv_secret_names.aws_access_key_id})"
    AWS_SECRET_ACCESS_KEY = "@Microsoft.KeyVault(VaultName=${azurerm_key_vault.main.name};SecretName=${local.kv_secret_names.aws_secret_access_key})"
    CALLBACK_SECRET       = "@Microsoft.KeyVault(VaultName=${azurerm_key_vault.main.name};SecretName=${local.kv_secret_names.callback_secret})"
  }

  tags = local.tags
}

# Function App kendi storage'ina (kod paketi + host) erisebilsin
resource "azurerm_role_assignment" "func_storage" {
  scope                = azurerm_storage_account.func.id
  role_definition_name = "Storage Blob Data Owner"
  principal_id         = azurerm_function_app_flex_consumption.api.identity[0].principal_id
}
