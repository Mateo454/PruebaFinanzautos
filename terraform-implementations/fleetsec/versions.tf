terraform {
  required_version = ">= 1.10.0" # use_lockfile (bloqueo nativo en S3) necesita 1.10 o superior

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Estado en S3, con un bucket y una clave por entorno. El backend no acepta variables, así que queda
  # vacío y cada entorno pasa sus valores en el init:
  #   terraform init -reconfigure "-backend-config=environments/<entorno>/backend.hcl"
  # El bucket tiene que existir antes del primer init. Cómo crearlo está en el README.
  backend "s3" {}
}
