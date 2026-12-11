variable "region" {
  description = "AWS bolgesi (AWS projesi 'Index Zero' bu bolgeye kilitli)."
  type        = string
  default     = "eu-north-1"
}

variable "lambda_zip_path" {
  description = "Thumbnail Lambda paketinin yolu (CI'da lambda/ klasorunden uretilir)."
  type        = string
  default     = "../../lambda/dist/lambda.zip"
}

variable "thumbnail_width" {
  description = "Thumbnail'in en fazla genisligi/yuksekligi (piksel)."
  type        = number
  default     = 480
}
