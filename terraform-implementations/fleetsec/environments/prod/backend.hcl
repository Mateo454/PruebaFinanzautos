# Estado del entorno de producción (cuenta de producción). El bucket y la CMK deben existir antes del primer init.
bucket       = "fleetsec-prod-tfstate-123456789012"
key          = "fleetsec/prod/terraform.tfstate"
region       = "us-east-2"
encrypt      = true
kms_key_id   = "alias/fleetsec-prod-tfstate"
use_lockfile = true
