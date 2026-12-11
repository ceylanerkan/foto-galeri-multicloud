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

# azurerm yerine azapi: azurerm_function_app_flex_consumption, managed identity secilse bile uygulamaya anahtarli bir
# AzureWebJobsStorage ayari ekler ve host kendi storage'ina baglanamaz (hashicorp/terraform-provider-azurerm#29149).
resource "azapi_resource" "api" {
  type      = "Microsoft.Web/sites@2024-04-01"
  name      = "func-${local.name}"
  parent_id = azurerm_resource_group.main.id
  location  = var.location

  identity {
    type = "SystemAssigned"
  }

  body = {
    kind = "functionapp,linux"
    properties = {
      serverFarmId = azurerm_service_plan.api.id
      httpsOnly    = true

      functionAppConfig = {
        deployment = {
          storage = {
            type           = "blobContainer"
            value          = "${azurerm_storage_account.func.primary_blob_endpoint}${azurerm_storage_container.deploy.name}"
            authentication = { type = "SystemAssignedIdentity" }
          }
        }
        runtime = {
          name    = "node"
          version = "22"
        }
        scaleAndConcurrency = {
          instanceMemoryMB     = 512
          maximumInstanceCount = 40
        }
      }

      siteConfig = {
        minTlsVersion = "1.2"
        cors          = { allowedOrigins = [local.web_origin, var.local_dev_origin] }
        appSettings   = [for name, value in local.api_settings : { name = name, value = value }]
      }
    }
  }

  ignore_casing          = true # Azure serverFarmId'yi farkli harflerle dondurur; sahte degisiklik gorunmesin
  response_export_values = ["properties.defaultHostName"]
  tags                   = local.tags

  lifecycle {
    # Azure portali, uygulamanin sayfasi acilinca bu etiketi kendisi ekler (Application Insights baglantisi)
    ignore_changes = [tags["hidden-link: /app-insights-resource-id"]]
  }
}

# Kullanici adi/parola ile kod yukleme kapali (deploy Entra ID token'i ile yapilir)
resource "azapi_update_resource" "api_no_basic_auth" {
  type      = "Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01"
  name      = "scm"
  parent_id = azapi_resource.api.id
  body      = { properties = { allow = false } }
}

# Ilk kurulum azurerm ile yapilmisti: uygulamayi silmeden azapi'ye tasi
moved {
  from = azurerm_function_app_flex_consumption.api
  to   = azapi_resource.api
}

locals {
  api_settings = {
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.main.connection_string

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
}

# Function App kendi storage'ina (kod paketi + host) erisebilsin
resource "azurerm_role_assignment" "func_storage" {
  scope                = azurerm_storage_account.func.id
  role_definition_name = "Storage Blob Data Owner"
  principal_id         = azapi_resource.api.identity[0].principal_id
}
