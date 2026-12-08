# Estado del entorno de staging (cuenta de staging). El bucket y la CMK deben existir antes del primer init.
bucket       = "fleetsec-staging-tfstate-222222222222"
key          = "fleetsec/staging/terraform.tfstate"
region       = "us-east-2"
encrypt      = true
kms_key_id   = "alias/fleetsec-staging-tfstate"
use_lockfile = true
