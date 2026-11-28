terraform {
  required_version = "1.17.1"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.71.0"
    }
  }

  backend "s3" {
    bucket       = "california-terraform-resources-state"
    key          = "dev/terraform.tfstate"
    region       = "us-west-1"
    use_lockfile = true
  }
}
