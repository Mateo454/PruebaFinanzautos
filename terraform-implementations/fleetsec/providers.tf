# Con offline_mode = true se puede correr validate y plan sin cuenta de AWS. El provider usa credenciales
# falsas y no valida nada contra la API. Para aplicar en una cuenta real va en false, con credenciales de verdad.

provider "aws" {
  region = var.region

  access_key = var.offline_mode ? "mock-access-key" : null
  secret_key = var.offline_mode ? "mock-secret-key" : null

  skip_credentials_validation = var.offline_mode
  skip_requesting_account_id  = var.offline_mode
  skip_metadata_api_check     = var.offline_mode
  skip_region_validation      = var.offline_mode

  default_tags {
    tags = local.tags
  }
}

# CloudFront y las ACL de WAF con scope CLOUDFRONT solo se pueden crear en us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  access_key = var.offline_mode ? "mock-access-key" : null
  secret_key = var.offline_mode ? "mock-secret-key" : null

  skip_credentials_validation = var.offline_mode
  skip_requesting_account_id  = var.offline_mode
  skip_metadata_api_check     = var.offline_mode
  skip_region_validation      = var.offline_mode

  default_tags {
    tags = local.tags
  }
}
