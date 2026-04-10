terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }

  # Uncomment and configure for remote state (e.g. S3 backend at Arvato pattern)
  # backend "s3" {
  #   bucket         = "your-tfstate-bucket"
  #   key            = "cloudwatch-alerting-pipeline/terraform.tfstate"
  #   region         = "eu-west-2"
  #   dynamodb_table = "terraform-state-lock"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "cloudwatch-alerting-pipeline"
      ManagedBy   = "terraform"
      Environment = var.environment
      Owner       = "morgan-ifidon"
    }
  }
}
