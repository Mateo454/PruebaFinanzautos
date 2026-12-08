terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

resource "aws_security_group" "staging_api_sg" {
  name        = "finanzautos-staging-api-sg"
  description = "Security group para staging sin 0.0.0.0/0 en puertos 22 y 3389"

  ingress {
    description = "Acceso interno a la API en puerto 3000"
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }

  egress {
    description = "Salida general controlada del servicio"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Project     = "FinanzautosPrueba"
    Environment = "staging"
    ManagedBy   = "terraform"
  }
}