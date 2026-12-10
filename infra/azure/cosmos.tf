# Veritabani: Cosmos DB (NoSQL), free tier (1000 RU/s + 25 GB ucretsiz; abonelik basina 1 hesap).
# Anahtarla erisim kapali: Function App yalnizca managed identity + Cosmos veri rolu ile baglanir.
resource "azurerm_cosmosdb_account" "main" {
  name                = "cosmos-${local.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = coalesce(var.cosmos_location, var.location)
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB"

  free_tier_enabled            = true
  local_authentication_enabled = false
  minimal_tls_version          = "Tls12"

  # Toplam throughput'u free tier sinirinda tut: fatura olusmasin
  capacity {
    total_throughput_limit = 1000
  }

  consistency_policy {
    consistency_level = "Session"
  }

  geo_location {
    location          = coalesce(var.cosmos_location, var.location)
    failover_priority = 0
  }

  tags = local.tags
}

resource "azurerm_cosmosdb_sql_database" "main" {
  name                = var.project
  resource_group_name = azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  throughput          = 400
}

resource "azurerm_cosmosdb_sql_container" "photos" {
  name                  = "photos"
  resource_group_name   = azurerm_resource_group.main.name
  account_name          = azurerm_cosmosdb_account.main.name
  database_name         = azurerm_cosmosdb_sql_database.main.name
  partition_key_paths   = ["/userId"]
  partition_key_version = 2
}

# Cosmos DB Built-in Data Contributor -> Function App managed identity
resource "azurerm_cosmosdb_sql_role_assignment" "api" {
  resource_group_name = azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  role_definition_id  = "${azurerm_cosmosdb_account.main.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002"
  principal_id        = azurerm_function_app_flex_consumption.api.identity[0].principal_id
  scope               = azurerm_cosmosdb_account.main.id
}

# Cosmos DB Built-in Data Reader -> portalda (Data Explorer) kayitlari gorecek kisi; yazamaz, silemez.
# Anahtarla erisim kapali oldugu icin abonelik sahibi bile bu rol olmadan veriyi goremez.
resource "azurerm_cosmosdb_sql_role_assignment" "data_reader" {
  count = var.cosmos_reader_object_id == "" ? 0 : 1

  resource_group_name = azurerm_resource_group.main.name
  account_name        = azurerm_cosmosdb_account.main.name
  role_definition_id  = "${azurerm_cosmosdb_account.main.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000001"
  principal_id        = var.cosmos_reader_object_id
  scope               = azurerm_cosmosdb_account.main.id
}
