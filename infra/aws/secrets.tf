# Cross-cloud secret'lar. Hepsi Terraform'da uretilir, hicbiri koda/repoya yazilmaz.
# (Degerler sifreli ve private remote state'te bulunur.)

# 1) Azure Function -> S3 presign kimligi: sadece bu bucket'ta en dar izinler
resource "aws_iam_user" "presigner" {
  name = "fotogaleri-api-presigner"
}

resource "aws_iam_user_policy" "presigner" {
  name = "s3-presign-photos"
  user = aws_iam_user.presigner.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "UploadOriginals"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "${aws_s3_bucket.photos.arn}/uploads/*"
      },
      {
        Sid      = "ReadPhotos"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = ["${aws_s3_bucket.photos.arn}/uploads/*", "${aws_s3_bucket.photos.arn}/thumbnails/*"]
      },
    ]
  })
}

resource "aws_iam_access_key" "presigner" {
  user = aws_iam_user.presigner.name
}

resource "azurerm_key_vault_secret" "aws_access_key_id" {
  name         = local.azure.key_vault_secret_names.aws_access_key_id
  value        = aws_iam_access_key.presigner.id
  key_vault_id = local.azure.key_vault_id
  content_type = "AWS IAM access key id (fotogaleri-api-presigner)"
}

resource "azurerm_key_vault_secret" "aws_secret_access_key" {
  name         = local.azure.key_vault_secret_names.aws_secret_access_key
  value        = aws_iam_access_key.presigner.secret
  key_vault_id = local.azure.key_vault_id
  content_type = "AWS IAM secret access key (fotogaleri-api-presigner)"
}

# 2) Lambda -> Azure API callback ortak sirri: AWS Secrets Manager + Azure Key Vault
resource "random_password" "callback" {
  length  = 48
  special = false
}

resource "aws_secretsmanager_secret" "callback" {
  name                    = "fotogaleri/lambda-callback-secret"
  description             = "Lambda'nin Azure API'ye callback yaparken gonderdigi ortak sir"
  recovery_window_in_days = 0 # odev ortami: destroy sonrasi ayni adla yeniden kurulabilsin
}

resource "aws_secretsmanager_secret_version" "callback" {
  secret_id     = aws_secretsmanager_secret.callback.id
  secret_string = random_password.callback.result
}

resource "azurerm_key_vault_secret" "callback" {
  name         = local.azure.key_vault_secret_names.callback_secret
  value        = random_password.callback.result
  key_vault_id = local.azure.key_vault_id
  content_type = "Lambda -> API callback shared secret"
}
