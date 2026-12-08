provider "aws" {
  region = var.region

  # En modo offline el provider usa llaves de relleno y no valida nada contra AWS.
  # No tienen formato AKIA a propósito, para que los escáneres de secretos no las marquen.
  access_key                  = var.offline_mode ? "mock-access-key" : null
  secret_key                  = var.offline_mode ? "mock-secret-key" : null
  skip_credentials_validation = var.offline_mode
  skip_requesting_account_id  = var.offline_mode
  skip_metadata_api_check     = var.offline_mode

  default_tags {
    tags = {
      Project  = "fleetpay-ir"
      Incident = var.incident_id
      Purpose  = "guardduty-threat-intel"
    }
  }
}
