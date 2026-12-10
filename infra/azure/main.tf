data "azurerm_client_config" "current" {}

# Global olarak benzersiz olmasi gereken adlar icin kisa ek (storage, key vault, cosmos, function, S3)
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

locals {
  suffix = random_string.suffix.result
  name   = "${var.project}-${local.suffix}"

  # S3 bucket AWS stack'inde olusturulur; adi burada belirlenir ki Function App ayarlarina yazilabilsin.
  photos_bucket_name = "${var.project}-photos-${local.suffix}"

  web_origin = "https://${azurerm_static_web_app.web.default_host_name}"

  tags = {
    project    = var.project
    managed_by = "terraform"
  }
}

resource "azurerm_resource_group" "main" {
  name     = "rg-${var.project}"
  location = var.location
  tags     = local.tags
}
