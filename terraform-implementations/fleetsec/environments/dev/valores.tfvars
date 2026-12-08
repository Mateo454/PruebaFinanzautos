# Desarrollo. Tiene su propia cuenta y su propia red, con los mismos controles de seguridad que producción.
# Solo cambian el tamaño, la retención y quién recibe las alertas. La cuenta, los certificados, los dominios
# y los correos son de ejemplo.

# General
offline_mode   = true # en una cuenta real va en false
account_id     = "111111111111"
region         = "us-east-2" # Ohio
azs            = ["us-east-2a", "us-east-2b", "us-east-2c"]
environment    = "dev"          # igual que el nombre de la carpeta; solo se acepta dev, staging o prod
elb_account_id = "033677994240" # cuenta de AWS que entrega los logs del ELB en us-east-2

extra_tags = {
  Owner               = "devsecops@fleetsec.example.com"
  DataClassification  = "internal" # sin datos reales de clientes
  Compliance          = "ISO27001-2022"
  CostCenter          = "fleetsec-dev"
  BusinessCriticality = "low"
}

# Dominios y certificados
certificate_arn            = "arn:aws:acm:us-east-2:111111111111:certificate/00000000-0000-0000-0000-000000000011"
cloudfront_certificate_arn = "arn:aws:acm:us-east-1:111111111111:certificate/00000000-0000-0000-0000-000000000012" # CloudFront exige us-east-1
public_domain              = "app.dev.fleetsec.example.com"
origin_domain              = "origin.dev.fleetsec.example.com"

# Red. Cada entorno usa un rango distinto por si algún día se conectan.
vpc_cidr                  = "10.10.0.0/16" # debe ser /16
interface_endpoints       = ["ecr.api", "ecr.dkr", "logs", "secretsmanager", "kms", "sts"]
app_external_egress_cidrs = []
flow_log_retention_days   = 30

# S3
object_lock_retention_days = 1 # COMPLIANCE no se puede acortar; con 1 día el entorno se limpia rápido
glacier_after_days         = 180
noncurrent_expire_days     = 365
alb_logs_expire_days       = 30

# RDS
db_engine_version         = "16"
db_parameter_group_family = "postgres16"
db_instance_class         = "db.t4g.medium"
db_allocated_storage      = 50
db_max_allocated_storage  = 100
db_name                   = "fleetsec"
db_master_username        = "fleetsec_admin"

# ECS
ecs_services = {
  api = {
    image         = "111111111111.dkr.ecr.us-east-2.amazonaws.com/fleetsec-api:1.1.0-dev"
    cpu           = 256
    memory        = 512
    desired_count = 1
  }
  worker = {
    image         = "111111111111.dkr.ecr.us-east-2.amazonaws.com/fleetsec-worker:1.1.0-dev"
    cpu           = 256
    memory        = 512
    desired_count = 1
  }
}

# WAF
waf_allowed_countries     = ["CO", "PE", "US"]
waf_rate_limit            = 1000
waf_auth_path_prefix      = "/auth"
waf_common_rules_in_count = ["SizeRestrictions_BODY", "NoUserAgent_HEADER"]
vpn_exception_cidrs       = []

# Monitoreo
alert_emails      = ["devsecops@fleetsec.example.com"]
guardduty_regions = ["us-east-2"] # sin datos reales basta con la región principal
