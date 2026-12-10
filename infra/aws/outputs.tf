output "photos_bucket" {
  value = aws_s3_bucket.photos.bucket
}

output "thumbnail_lambda_name" {
  value = aws_lambda_function.thumbnail.function_name
}

output "callback_secret_arn" {
  value = aws_secretsmanager_secret.callback.arn
}

output "presigner_iam_user" {
  value = aws_iam_user.presigner.name
}
