# Front end: Static Web Apps (Free). Icerik GitHub Actions ile yuklenir;
# deployment token repoda saklanmaz, her deploy'da `az staticwebapp secrets list` ile alinir.
resource "azurerm_static_web_app" "web" {
  name                = "swa-${local.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.static_web_app_location
  sku_tier            = "Free"
  sku_size            = "Free"
  tags                = local.tags

  lifecycle {
    # Front end deploy adimi repo adresini ve dali kaynaga kendisi yazar
    ignore_changes = [repository_url, repository_branch]
  }
}
