terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # AWS'de uretilen cross-cloud secret'lari Azure Key Vault'a yazmak ve Azure state'ini okumak icin
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # State: bootstrap/aws.ps1 ile elle olusturulan S3 bucket (versioning acik, public kapali).
  backend "s3" {
    bucket       = "tfstate-erkan333"
    key          = "aws.tfstate"
    region       = "eu-north-1"
    encrypt      = true
    use_lockfile = true
  }
}
