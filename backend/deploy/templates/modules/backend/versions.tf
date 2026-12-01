terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    # Secreto compartido entre CloudFront y el ALB (D-44).
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
