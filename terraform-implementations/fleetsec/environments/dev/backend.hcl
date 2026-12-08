# Estado del entorno de desarrollo (cuenta de desarrollo). El bucket y la CMK deben existir antes del primer init.
bucket       = "fleetsec-dev-tfstate-111111111111"
key          = "fleetsec/dev/terraform.tfstate"
region       = "us-east-2"
encrypt      = true
kms_key_id   = "alias/fleetsec-dev-tfstate"
use_lockfile = true
