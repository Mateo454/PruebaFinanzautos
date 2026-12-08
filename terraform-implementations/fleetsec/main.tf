locals {
  name_prefix      = "fleetsec-${var.environment}"
  log_group_prefix = "/ecs/${local.name_prefix}"

  # Todo recurso lleva estas etiquetas para el inventario y la clasificación de activos (ISO 27001 A.5.9 y A.5.12).
  tags = merge(var.extra_tags, {
    Project     = "FleetSec"
    Environment = var.environment
    ManagedBy   = "terraform"
  })

  # El rol de ejecución solo puede bajar imágenes del repositorio de ECR de su servicio. El ARN sale de la
  # URI de la imagen (cuenta.dkr.ecr.región.amazonaws.com/repo:tag). Si la imagen no es de ECR, la lista queda vacía.
  ecr_repository_arns = {
    for name, svc in var.ecs_services : name => [
      for m in regexall("^(\\d{12})\\.dkr\\.ecr\\.([a-z0-9-]+)\\.amazonaws\\.com/([^:@]+)", svc.image) :
      "arn:aws:ecr:${m[1]}:${m[0]}:repository/${m[2]}"
    ]
  }
}

module "kms" {
  source = "../../terraform-modules/kms"

  name_prefix = local.name_prefix
  account_id  = var.account_id
  region      = var.region
  tags        = local.tags

  keys = {
    rds = { description = "CMK de RDS: disco, Performance Insights y secreto" }
    s3  = { description = "CMK del bucket de datos" }
    ecs = { description = "CMK de ECS: logs de las tareas", cloudwatch_logs = true }
    logs = {
      description = "CMK de logs: CloudTrail, Config, Flow Logs, SNS y log groups"
      service_principals = [
        "cloudtrail.amazonaws.com",
        "delivery.logs.amazonaws.com",
        "config.amazonaws.com",
        "cloudwatch.amazonaws.com",
        "events.amazonaws.com",
      ]
      cloudwatch_logs = true
    }
  }
}

module "s3" {
  source = "../../terraform-modules/s3"

  name_prefix                = local.name_prefix
  account_id                 = var.account_id
  s3_kms_key_arn             = module.kms.key_arns["s3"]
  logs_kms_key_arn           = module.kms.key_arns["logs"]
  object_lock_retention_days = var.object_lock_retention_days
  glacier_after_days         = var.glacier_after_days
  noncurrent_expire_days     = var.noncurrent_expire_days
  alb_logs_expire_days       = var.alb_logs_expire_days
  elb_account_id             = var.elb_account_id
  tags                       = local.tags
}

module "vpc" {
  source = "../../terraform-modules/vpc"

  name_prefix               = local.name_prefix
  region                    = var.region
  azs                       = var.azs
  cidr_block                = var.vpc_cidr
  interface_endpoints       = var.interface_endpoints
  app_external_egress_cidrs = var.app_external_egress_cidrs
  flow_log_retention_days   = var.flow_log_retention_days
  flow_logs_bucket_arn      = module.s3.logs_bucket_arn
  logs_kms_key_arn          = module.kms.key_arns["logs"]
  tags                      = local.tags
}

module "rds" {
  source = "../../terraform-modules/rds"

  name_prefix            = local.name_prefix
  subnet_ids             = module.vpc.data_subnet_ids
  security_group_id      = module.vpc.rds_security_group_id
  kms_key_arn            = module.kms.key_arns["rds"]
  engine_version         = var.db_engine_version
  parameter_group_family = var.db_parameter_group_family
  instance_class         = var.db_instance_class
  allocated_storage      = var.db_allocated_storage
  max_allocated_storage  = var.db_max_allocated_storage
  db_name                = var.db_name
  master_username        = var.db_master_username
  tags                   = local.tags
}

module "iam" {
  source = "../../terraform-modules/iam"

  name_prefix      = local.name_prefix
  account_id       = var.account_id
  region           = var.region
  log_group_prefix = local.log_group_prefix
  tags             = local.tags

  services = {
    api = {
      ecr_repository_arns = local.ecr_repository_arns["api"]
      secret_arns         = [module.rds.secret_arn]
      secret_kms_key_arns = [module.kms.key_arns["rds"]]
      s3_object_arns      = ["${module.s3.data_bucket_arn}/api/*"]
      s3_kms_key_arns     = [module.kms.key_arns["s3"]]
    }
    worker = {
      ecr_repository_arns = local.ecr_repository_arns["worker"]
      secret_arns         = [module.rds.secret_arn]
      secret_kms_key_arns = [module.kms.key_arns["rds"]]
    }
  }
}

module "ecs_alb" {
  source = "../../terraform-modules/ecs-alb"

  name_prefix           = local.name_prefix
  region                = var.region
  vpc_id                = module.vpc.vpc_id
  public_subnet_ids     = module.vpc.public_subnet_ids
  app_subnet_ids        = module.vpc.app_subnet_ids
  alb_security_group_id = module.vpc.alb_security_group_id
  app_security_group_id = module.vpc.app_security_group_id
  certificate_arn       = var.certificate_arn
  alb_logs_bucket_id    = module.s3.alb_logs_bucket_id
  ecs_kms_key_arn       = module.kms.key_arns["ecs"]
  db_secret_arn         = module.rds.secret_arn
  log_group_prefix      = local.log_group_prefix
  default_service       = "api"
  tags                  = local.tags

  services = {
    api = {
      image              = var.ecs_services.api.image
      cpu                = var.ecs_services.api.cpu
      memory             = var.ecs_services.api.memory
      desired_count      = var.ecs_services.api.desired_count
      execution_role_arn = module.iam.execution_role_arns["api"]
      task_role_arn      = module.iam.task_role_arns["api"]
      expose             = true
    }
    worker = {
      image              = var.ecs_services.worker.image
      cpu                = var.ecs_services.worker.cpu
      memory             = var.ecs_services.worker.memory
      desired_count      = var.ecs_services.worker.desired_count
      execution_role_arn = module.iam.execution_role_arns["worker"]
      task_role_arn      = module.iam.task_role_arns["worker"]
    }
  }
}

module "waf_alb" {
  source = "../../terraform-modules/waf"

  name                    = "${local.name_prefix}-alb"
  scope                   = "REGIONAL"
  allowed_countries       = var.waf_allowed_countries
  rate_limit              = var.waf_rate_limit
  auth_path_prefix        = var.waf_auth_path_prefix
  common_rules_in_count   = var.waf_common_rules_in_count
  exception_ips           = var.vpn_exception_cidrs
  log_kms_key_arn         = module.kms.key_arns["logs"]
  associate_resource_arns = [module.ecs_alb.alb_arn]
  tags                    = local.tags
}

# CloudFront y su WAF tienen que estar en us-east-1. El log group de esa ACL solo acepta una CMK
# de su misma región, por eso lleva su propia llave en Virginia.
module "kms_us_east_1" {
  source    = "../../terraform-modules/kms"
  providers = { aws = aws.us_east_1 }

  name_prefix = "${local.name_prefix}-global"
  account_id  = var.account_id
  region      = "us-east-1"
  tags        = local.tags

  keys = {
    waf = { description = "CMK de los logs del WAF de CloudFront (us-east-1)", cloudwatch_logs = true }
  }
}

module "waf_cloudfront" {
  source    = "../../terraform-modules/waf"
  providers = { aws = aws.us_east_1 }

  name                  = "${local.name_prefix}-cloudfront"
  scope                 = "CLOUDFRONT"
  allowed_countries     = var.waf_allowed_countries
  rate_limit            = var.waf_rate_limit
  auth_path_prefix      = var.waf_auth_path_prefix
  common_rules_in_count = var.waf_common_rules_in_count
  exception_ips         = var.vpn_exception_cidrs
  log_kms_key_arn       = module.kms_us_east_1.key_arns["waf"]
  tags                  = local.tags
}

module "cdn" {
  source    = "../../terraform-modules/cdn"
  providers = { aws = aws.us_east_1 }

  name_prefix         = local.name_prefix
  origin_domain_name  = var.origin_domain
  acm_certificate_arn = var.cloudfront_certificate_arn
  aliases             = [var.public_domain]
  web_acl_arn         = module.waf_cloudfront.web_acl_arn
  tags                = local.tags
}

module "monitoring" {
  source = "../../terraform-modules/monitoring"

  name_prefix       = local.name_prefix
  account_id        = var.account_id
  region            = var.region
  logs_bucket_id    = module.s3.logs_bucket_id
  logs_bucket_arn   = module.s3.logs_bucket_arn
  data_bucket_arn   = module.s3.data_bucket_arn
  logs_kms_key_arn  = module.kms.key_arns["logs"]
  alert_emails      = var.alert_emails
  guardduty_regions = var.guardduty_regions
  tags              = local.tags
}
