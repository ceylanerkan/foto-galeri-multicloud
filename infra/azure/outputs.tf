# Bu ciktilar AWS stack'i (terraform_remote_state) ve deploy workflow'u tarafindan kullanilir.
# Hicbiri secret degildir.

output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "tenant_id" {
  value = data.azurerm_client_config.current.tenant_id
}

output "function_app_name" {
  value = azurerm_function_app_flex_consumption.api.name
}

output "api_base_url" {
  value = "https://${azurerm_function_app_flex_consumption.api.default_hostname}"
}

output "static_web_app_name" {
  value = azurerm_static_web_app.web.name
}

output "web_url" {
  value = local.web_origin
}

output "local_dev_origin" {
  value = var.local_dev_origin
}

output "spa_client_id" {
  value = azuread_application.spa.client_id
}

output "api_client_id" {
  value = azuread_application.api.client_id
}

output "api_scope" {
  value = "api://${azuread_application.api.client_id}/access_as_user"
}

output "key_vault_name" {
  value = azurerm_key_vault.main.name
}

output "key_vault_id" {
  value = azurerm_key_vault.main.id
  # AWS stack secret yazmadan once RBAC yayilmis olsun
  depends_on = [time_sleep.kv_rbac]
}

output "key_vault_secret_names" {
  value = local.kv_secret_names
}

output "photos_bucket_name" {
  value = local.photos_bucket_name
}

output "aws_region" {
  value = var.aws_region
}
