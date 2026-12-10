# Serverless function (HTTP DISI tetik): S3 ObjectCreated (uploads/) -> thumbnail uret -> Azure API'ye bildir
locals {
  lambda_name = "fotogaleri-thumbnail"
}

resource "aws_cloudwatch_log_group" "thumbnail" {
  name              = "/aws/lambda/${local.lambda_name}"
  retention_in_days = 7
}

resource "aws_iam_role" "thumbnail" {
  name = "${local.lambda_name}-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "thumbnail" {
  name = "thumbnail-least-privilege"
  role = aws_iam_role.thumbnail.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadOriginals"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.photos.arn}/uploads/*"
      },
      {
        Sid      = "WriteThumbnails"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "${aws_s3_bucket.photos.arn}/thumbnails/*"
      },
      {
        Sid      = "ReadCallbackSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = aws_secretsmanager_secret.callback.arn
      },
      {
        Sid      = "WriteLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.thumbnail.arn}:*"
      },
    ]
  })
}

resource "aws_lambda_function" "thumbnail" {
  function_name    = local.lambda_name
  role             = aws_iam_role.thumbnail.arn
  runtime          = "nodejs22.x"
  architectures    = ["x86_64"]
  handler          = "src/index.handler"
  filename         = var.lambda_zip_path
  source_code_hash = filebase64sha256(var.lambda_zip_path)
  memory_size      = 1024
  timeout          = 30

  environment {
    variables = {
      API_BASE_URL        = local.azure.api_base_url
      CALLBACK_SECRET_ARN = aws_secretsmanager_secret.callback.arn
      THUMBNAIL_WIDTH     = tostring(var.thumbnail_width)
    }
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.thumbnail.name
  }

  depends_on = [aws_iam_role_policy.thumbnail]
}

resource "aws_lambda_permission" "s3_invoke" {
  statement_id   = "AllowS3Invoke"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.thumbnail.function_name
  principal      = "s3.amazonaws.com"
  source_arn     = aws_s3_bucket.photos.arn
  source_account = data.aws_caller_identity.current.account_id
}

# Yalnizca uploads/ tetikler; Lambda thumbnails/'a yazdigi icin sonsuz dongu olmaz
resource "aws_s3_bucket_notification" "photos" {
  bucket = aws_s3_bucket.photos.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.thumbnail.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "uploads/"
  }

  depends_on = [aws_lambda_permission.s3_invoke]
}
