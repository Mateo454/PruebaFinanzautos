terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # El estado queda local porque esto es del incidente y no del baseline.
  # Para una cuenta real conviene un backend "s3" como el de terraform-implementations.
}
