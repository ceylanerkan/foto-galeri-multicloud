variable "project" {
  description = "Kaynak adlarinda kullanilan kisa proje adi."
  type        = string
  default     = "fotogaleri"
}

variable "location" {
  description = "Azure bolgesi. Sweden Central: AWS tarafi (eu-north-1, Stockholm) ile ayni sehir. West Europe bu abonelikte yeni musteri kabul etmiyor."
  type        = string
  default     = "swedencentral"
}

variable "static_web_app_location" {
  description = "Static Web Apps yalnizca birkac bolgede olusturulabilir; icerik zaten global CDN'den sunulur."
  type        = string
  default     = "eastus2"
}

variable "cosmos_location" {
  description = "Cosmos DB bolgesi. Bos birakilirsa var.location kullanilir (bolgede kapasite sorunu olursa degistir)."
  type        = string
  default     = null
}

variable "cosmos_reader_object_id" {
  description = "Cosmos DB kayitlarini portalda salt-okur gorecek Entra kullanicisinin object ID'si. Bos birakilirsa rol verilmez."
  type        = string
  default     = ""
}

variable "aws_region" {
  description = "Fotograflarin tutuldugu S3 bucket'inin AWS bolgesi (AWS projesi bu bolgeye kilitli)."
  type        = string
  default     = "eu-north-1"
}

variable "local_dev_origin" {
  description = "Yerel gelistirme sunucusunun adresi (Vite). CORS ve Entra redirect URI icin."
  type        = string
  default     = "http://localhost:5173"
}
