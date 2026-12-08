# Producción, en su propia cuenta y alineada con ISO/IEC 27001:2022.
# La cuenta, los certificados, los dominios, los correos y las IP son de ejemplo. Cámbialos por los reales antes de aplicar.

# General
offline_mode   = true # en una cuenta real va en false
account_id     = "123456789012"
region         = "us-east-2" # Ohio
azs            = ["us-east-2a", "us-east-2b", "us-east-2c"]
environment    = "prod"         # igual que el nombre de la carpeta; solo se acepta dev, staging o prod
elb_account_id = "033677994240" # cuenta de AWS que entrega los logs del ELB en us-east-2

# Inventario, clasificación y responsable de los activos (A.5.9, A.5.12 y A.5.2).
extra_tags = {
  Owner               = "devsecops@fleetsec.example.com"
  DataClassification  = "confidential"
  Compliance          = "ISO27001-2022"
  CostCenter          = "fleetsec-prod"
  BusinessCriticality = "high"
}

# Dominios y certificados
certificate_arn            = "arn:aws:acm:us-east-2:123456789012:certificate/00000000-0000-0000-0000-000000000001"
cloudfront_certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000002" # CloudFront exige us-east-1
public_domain              = "app.fleetsec.example.com"
origin_domain              = "origin.fleetsec.example.com"

# Red en 3 capas (A.8.20 y A.8.22)
vpc_cidr                  = "10.20.0.0/16" # debe ser /16
interface_endpoints       = ["ecr.api", "ecr.dkr", "logs", "secretsmanager", "kms", "sts"]
app_external_egress_cidrs = [] # vacío, la capa app no sale a internet. Aquí van solo CIDR de APIs aprobadas (443)
flow_log_retention_days   = 365

# S3 (A.8.13 copias, A.8.15 registros, A.8.24 cifrado)
object_lock_retention_days = 365 # COMPLIANCE no se puede acortar. Los registros quedan intactos un año
glacier_after_days         = 180
noncurrent_expire_days     = 365
alb_logs_expire_days       = 365 # misma retención que el resto de registros

# RDS (A.8.13 y A.8.24)
db_engine_version         = "16"
db_parameter_group_family = "postgres16"
db_instance_class         = "db.m6g.large" # sin créditos de ráfaga, con capacidad sostenida
db_allocated_storage      = 200
db_max_allocated_storage  = 1000
db_name                   = "fleetsec"
db_master_username        = "fleetsec_admin"

# ECS (A.8.14). La API corre una tarea por AZ.
ecs_services = {
  api = {
    image         = "123456789012.dkr.ecr.us-east-2.amazonaws.com/fleetsec-api:1.0.0" # siempre una versión fija, nunca :latest
    cpu           = 512
    memory        = 1024
    desired_count = 3
  }
  worker = {
    image         = "123456789012.dkr.ecr.us-east-2.amazonaws.com/fleetsec-worker:1.0.0"
    cpu           = 512
    memory        = 1024
    desired_count = 2
  }
}

# WAF (A.8.23 y A.8.26)
waf_allowed_countries     = ["CO", "PE", "US"]
waf_rate_limit            = 1000 # solicitudes por IP cada 5 minutos en las rutas de waf_auth_path_prefix
waf_auth_path_prefix      = "/auth"
waf_common_rules_in_count = ["SizeRestrictions_BODY", "NoUserAgent_HEADER"] # el resto del CommonRuleSet bloquea; el motivo está en el README
vpn_exception_cidrs       = ["203.0.113.10/32", "198.51.100.20/32"]         # VPN corporativas de ejemplo; solo se saltan la regla geográfica

# Monitoreo y respuesta a incidentes (A.8.15, A.8.16 y A.5.24)
alert_emails = ["soc@fleetsec.example.com", "devsecops@fleetsec.example.com"] # cada correo tiene que confirmar la suscripción de SNS
guardduty_regions = [
  "us-east-1", "us-east-2", "us-west-1", "us-west-2", "ca-central-1", "sa-east-1",
  "eu-west-1", "eu-west-2", "eu-west-3", "eu-central-1", "eu-north-1",
  "ap-south-1", "ap-northeast-1", "ap-northeast-2", "ap-northeast-3", "ap-southeast-1", "ap-southeast-2",
]
