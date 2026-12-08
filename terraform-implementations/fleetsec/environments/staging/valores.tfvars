# Staging (preproducción). Tiene su propia cuenta y los mismos controles que producción, con tamaño y
# retención intermedios. Aquí se prueban los cambios antes de llevarlos a producción. Los datos son de ejemplo.

# General
offline_mode   = true # en una cuenta real va en false
account_id     = "222222222222"
region         = "us-east-2" # Ohio
azs            = ["us-east-2a", "us-east-2b", "us-east-2c"]
environment    = "staging"      # igual que el nombre de la carpeta; solo se acepta dev, staging o prod
elb_account_id = "033677994240" # cuenta de AWS que entrega los logs del ELB en us-east-2

extra_tags = {
  Owner               = "devsecops@fleetsec.example.com"
  DataClassification  = "confidential" # puede tener copias de datos anonimizados
  Compliance          = "ISO27001-2022"
  CostCenter          = "fleetsec-staging"
  BusinessCriticality = "medium"
}

# Dominios y certificados
certificate_arn            = "arn:aws:acm:us-east-2:222222222222:certificate/00000000-0000-0000-0000-000000000021"
cloudfront_certificate_arn = "arn:aws:acm:us-east-1:222222222222:certificate/00000000-0000-0000-0000-000000000022" # CloudFront exige us-east-1
public_domain              = "app.staging.fleetsec.example.com"
origin_domain              = "origin.staging.fleetsec.example.com"

# Red
vpc_cidr                  = "10.30.0.0/16" # debe ser /16
interface_endpoints       = ["ecr.api", "ecr.dkr", "logs", "secretsmanager", "kms", "sts"]
app_external_egress_cidrs = []
flow_log_retention_days   = 90

# S3
object_lock_retention_days = 30 # COMPLIANCE no se puede acortar después
glacier_after_days         = 180
noncurrent_expire_days     = 365
alb_logs_expire_days       = 90

# RDS
db_engine_version         = "16"
db_parameter_group_family = "postgres16"
db_instance_class         = "db.t4g.large"
db_allocated_storage      = 100
db_max_allocated_storage  = 300
db_name                   = "fleetsec"
db_master_username        = "fleetsec_admin"

# ECS
ecs_services = {
  api = {
    image         = "222222222222.dkr.ecr.us-east-2.amazonaws.com/fleetsec-api:1.1.0-rc1"
    cpu           = 512
    memory        = 1024
    desired_count = 2
  }
  worker = {
    image         = "222222222222.dkr.ecr.us-east-2.amazonaws.com/fleetsec-worker:1.1.0-rc1"
    cpu           = 512
    memory        = 1024
    desired_count = 1
  }
}

# WAF
waf_allowed_countries     = ["CO", "PE", "US"]
waf_rate_limit            = 1000
waf_auth_path_prefix      = "/auth"
waf_common_rules_in_count = ["SizeRestrictions_BODY", "NoUserAgent_HEADER"]
vpn_exception_cidrs       = ["203.0.113.10/32"]

# Monitoreo
alert_emails = ["devsecops@fleetsec.example.com", "qa@fleetsec.example.com"]
guardduty_regions = [
  "us-east-1", "us-east-2", "us-west-1", "us-west-2", "ca-central-1", "sa-east-1",
  "eu-west-1", "eu-west-2", "eu-west-3", "eu-central-1", "eu-north-1",
  "ap-south-1", "ap-northeast-1", "ap-northeast-2", "ap-northeast-3", "ap-southeast-1", "ap-southeast-2",
]
