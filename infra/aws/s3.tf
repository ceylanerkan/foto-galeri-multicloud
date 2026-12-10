# Object storage: PRIVATE S3 bucket
#   uploads/<userId>/<photoId>.<ext>     tarayicinin presigned PUT ile yukledigi orijinaller
#   thumbnails/<userId>/<photoId>.jpg    Lambda'nin urettigi kucuk resimler
# Disaridan erisim yalnizca API'nin urettigi kisa omurlu presigned URL'lerle.
resource "aws_s3_bucket" "photos" {
  bucket        = local.azure.photos_bucket_name
  force_destroy = true # odev ortami: destroy icerikle birlikte silebilsin
}

resource "aws_s3_bucket_public_access_block" "photos" {
  bucket                  = aws_s3_bucket.photos.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "photos" {
  bucket = aws_s3_bucket.photos.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "photos" {
  bucket = aws_s3_bucket.photos.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Sadece HTTPS istekleri
resource "aws_s3_bucket_policy" "photos" {
  bucket = aws_s3_bucket.photos.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.photos.arn, "${aws_s3_bucket.photos.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.photos]
}

# Tarayici dosyayi dogrudan S3'e PUT eder: yalnizca SWA adresi (ve yerel gelistirme) izinli
resource "aws_s3_bucket_cors_configuration" "photos" {
  bucket = aws_s3_bucket.photos.id
  cors_rule {
    allowed_methods = ["PUT", "GET"]
    allowed_origins = [local.azure.web_url, local.azure.local_dev_origin]
    allowed_headers = ["content-type"]
    max_age_seconds = 3000
  }
}
