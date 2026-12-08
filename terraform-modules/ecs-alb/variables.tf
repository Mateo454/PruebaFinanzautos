variable "name_prefix" {
  description = "Prefijo de nombres, por ejemplo fleetsec-prod."
  type        = string
}

variable "region" {
  description = "Región principal."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  description = "Subredes públicas donde vive el ALB."
  type        = list(string)
}

variable "app_subnet_ids" {
  description = "Subredes de la capa app donde corren las tareas."
  type        = list(string)
}

variable "alb_security_group_id" {
  type = string
}

variable "app_security_group_id" {
  type = string
}

variable "certificate_arn" {
  description = "Certificado ACM del listener HTTPS."
  type        = string
}

variable "alb_logs_bucket_id" {
  description = "Bucket SSE-S3 para los access logs del ALB."
  type        = string
}

variable "ecs_kms_key_arn" {
  description = "CMK de ECS: cifra los log groups de las tareas."
  type        = string
}

variable "db_secret_arn" {
  description = "Secreto con la credencial de RDS; se inyecta en el contenedor como DB_SECRET."
  type        = string
}

variable "log_group_prefix" {
  description = "Prefijo de los log groups; debe coincidir con el del módulo iam."
  type        = string
}

variable "default_service" {
  description = "Servicio expuesto que recibe el tráfico por defecto del ALB."
  type        = string
}

variable "services" {
  description = "Servicios ECS Fargate. expose = true los publica detrás del ALB."
  type = map(object({
    image              = string
    execution_role_arn = string
    task_role_arn      = string
    container_port     = optional(number, 8080)
    cpu                = optional(number, 256)
    memory             = optional(number, 512)
    desired_count      = optional(number, 2)
    expose             = optional(bool, false)
    health_check_path  = optional(string, "/health")
  }))
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
