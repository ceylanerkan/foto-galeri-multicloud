# Microsoft Entra ID: iki app registration
#   - API  (fotogaleri-api): access_as_user scope'unu yayinlar, token'in audience'i budur
#   - SPA  (fotogaleri-web): kullanici girisi (MSAL.js), API scope'u icin token ister
# Uygulamalar GitHub Actions kimligi (Application.ReadWrite.OwnedBy) tarafindan olusturulur ve sahiplenilir.

data "azuread_client_config" "current" {}

resource "random_uuid" "api_scope" {}

resource "azuread_application" "api" {
  display_name     = "${var.project}-api"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  api {
    requested_access_token_version = 2

    oauth2_permission_scope {
      id                         = random_uuid.api_scope.result
      value                      = "access_as_user"
      type                       = "User"
      enabled                    = true
      admin_consent_display_name = "Foto galeri API erisimi"
      admin_consent_description  = "Oturum acan kullanicinin kendi fotograflarini yuklemesine ve listelemesine izin verir."
      user_consent_display_name  = "Foto galeri API erisimi"
      user_consent_description   = "Kendi fotograflarinizi yuklemenize ve listelemenize izin verir."
    }
  }

  lifecycle {
    # identifier_uris ayri kaynakta yonetiliyor; owners yalnizca ilk olusturmada ayarlanir
    ignore_changes = [identifier_uris, owners]
  }
}

resource "azuread_application_identifier_uri" "api" {
  application_id = azuread_application.api.id
  identifier_uri = "api://${azuread_application.api.client_id}"
}

resource "azuread_service_principal" "api" {
  client_id = azuread_application.api.client_id
  owners    = [data.azuread_client_config.current.object_id]

  lifecycle {
    ignore_changes = [owners]
  }
}

resource "azuread_application" "spa" {
  display_name     = "${var.project}-web"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  single_page_application {
    redirect_uris = ["${local.web_origin}/", "${var.local_dev_origin}/"]
  }

  required_resource_access {
    resource_app_id = azuread_application.api.client_id

    resource_access {
      id   = random_uuid.api_scope.result
      type = "Scope"
    }
  }

  lifecycle {
    ignore_changes = [owners]
  }
}

resource "azuread_service_principal" "spa" {
  client_id = azuread_application.spa.client_id
  owners    = [data.azuread_client_config.current.object_id]

  lifecycle {
    ignore_changes = [owners]
  }
}

# SPA'yi API icin on-yetkilendir: kullaniciya ayrica API onay ekrani cikmaz
resource "azuread_application_pre_authorized" "spa" {
  application_id       = azuread_application.api.id
  authorized_client_id = azuread_application.spa.client_id
  permission_ids       = [random_uuid.api_scope.result]
}
