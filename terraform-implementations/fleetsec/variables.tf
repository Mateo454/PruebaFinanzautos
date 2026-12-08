# Ninguna variable tiene valor por defecto. Cada entorno pone los suyos en environments/<entorno>/valores.tfvars.

# General

variable "extra_tags" {
  description = "Etiquetas de gobierno que llevan todos los recursos (responsable, clasificación, normativa, centro de costos)."
  type        = map(string)
}

variable "offline_mode" {
  description = "true = plan sin cuenta AWS (credenciales falsas). false = cuenta real."
  type        = bool
}

variable "account_id" {
  description = "ID de la cuenta AWS (12 dígitos)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id debe tener 12 dígitos."
  }
}

variable "region" {
  description = "Región principal."
  type        = string
}

variable "azs" {
  description = "Tres zonas de disponibilidad de la región."
  type        = list(string)
}

variable "environment" {
  description = "Nombre del entorno; entra en los nombres de los recursos."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment debe ser dev, staging o prod."
  }
}

variable "elb_account_id" {
  description = "Cuenta de AWS que entrega los logs del ELB en la región (033677994240 = us-east-2 Ohio)."
  type        = string
}

# Dominios y certificados

variable "certificate_arn" {
  description = "Certificado ACM en la región principal para el listener HTTPS del ALB."
  type        = string
}

variable "cloudfront_certificate_arn" {
  description = "Certificado ACM en us-east-1 para CloudFront."
  type        = string
}

variable "public_domain" {
  description = "Dominio público servido por CloudFront."
  type        = string
}

variable "origin_domain" {
  description = "Dominio del origen (alias DNS del ALB) cubierto por certificate_arn."
  type        = string
}

# Red

variable "vpc_cidr" {
  description = "CIDR de la VPC (debe ser un /16)."
  type        = string
}

variable "interface_endpoints" {
  description = "Servicios con VPC endpoint de interfaz en la capa app."
  type        = list(string)
}

variable "app_external_egress_cidrs" {
  description = "CIDR de APIs externas a las que la capa app puede salir por 443 (usa el NAT). Vacío = sin salida a internet."
  type        = list(string)
}

variable "flow_log_retention_days" {
  description = "Retención del log group de VPC Flow Logs."
  type        = number
}

# S3

variable "object_lock_retention_days" {
  description = "Retención COMPLIANCE del bucket de logs. Es irreversible: 1 día en pruebas, 365 o más en producción."
  type        = number
}

variable "glacier_after_days" {
  description = "Días antes de pasar objetos a Glacier (datos y logs)."
  type        = number
}

variable "noncurrent_expire_days" {
  description = "Días que se conservan las versiones no vigentes del bucket de datos."
  type        = number
}

variable "alb_logs_expire_days" {
  description = "Días que se conservan los access logs del ALB."
  type        = number
}

# RDS

variable "db_engine_version" {
  description = "Versión de PostgreSQL (solo la mayor deja que RDS elija la menor vigente)."
  type        = string
}

variable "db_parameter_group_family" {
  description = "Familia del parameter group; debe coincidir con la versión mayor."
  type        = string
}

variable "db_instance_class" {
  description = "Clase de la instancia RDS."
  type        = string
}

variable "db_allocated_storage" {
  description = "Almacenamiento inicial en GiB."
  type        = number
}

variable "db_max_allocated_storage" {
  description = "Tope del autoescalado de almacenamiento en GiB."
  type        = number
}

variable "db_name" {
  description = "Nombre de la base inicial."
  type        = string
}

variable "db_master_username" {
  description = "Usuario maestro; la contraseña la genera y rota RDS en Secrets Manager."
  type        = string
}

# ECS

variable "ecs_services" {
  description = "Imagen y tamaño de cada servicio ECS Fargate."
  type = object({
    api = object({
      image         = string
      cpu           = number
      memory        = number
      desired_count = number
    })
    worker = object({
      image         = string
      cpu           = number
      memory        = number
      desired_count = number
    })
  })
}

# WAF

variable "waf_allowed_countries" {
  description = "Países permitidos (ISO 3166-1 alfa-2)."
  type        = list(string)
}

variable "waf_rate_limit" {
  description = "Solicitudes por IP cada 5 minutos sobre el endpoint de autenticación."
  type        = number
}

variable "waf_auth_path_prefix" {
  description = "Prefijo de ruta del endpoint de autenticación."
  type        = string
}

variable "waf_common_rules_in_count" {
  description = "Reglas de AWSManagedRulesCommonRuleSet que quedan en COUNT (el resto, en BLOCK)."
  type        = list(string)
}

variable "vpn_exception_cidrs" {
  description = "IP de salida de VPN corporativas que saltan la geo-restricción."
  type        = list(string)
}

# Monitoreo

variable "alert_emails" {
  description = "Correos que reciben alarmas y hallazgos GuardDuty HIGH+."
  type        = list(string)
}

variable "guardduty_regions" {
  description = "Regiones donde se habilita GuardDuty."
  type        = list(string)
}
