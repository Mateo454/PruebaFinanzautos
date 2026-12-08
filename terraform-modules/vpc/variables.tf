variable "name_prefix" {
  description = "Prefijo de nombres, por ejemplo fleetsec-prod."
  type        = string
}

variable "region" {
  description = "Región principal (para los nombres de los VPC endpoints)."
  type        = string
}

variable "azs" {
  description = "Zonas de disponibilidad. Se crea una subred por capa en cada una."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2 && length(var.azs) <= 8
    error_message = "Usa entre 2 y 8 zonas de disponibilidad."
  }
}

variable "cidr_block" {
  description = "CIDR de la VPC. El cálculo de subredes asume un /16."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = endswith(var.cidr_block, "/16")
    error_message = "El módulo calcula las subredes sobre un /16."
  }
}

variable "container_port" {
  description = "Puerto en el que escuchan los contenedores ECS."
  type        = number
  default     = 8080
}

variable "db_port" {
  description = "Puerto de la base de datos."
  type        = number
  default     = 5432
}

variable "interface_endpoints" {
  description = "Servicios con VPC endpoint de interfaz en la capa app."
  type        = list(string)
  default     = ["ecr.api", "ecr.dkr", "logs", "secretsmanager", "kms", "sts"]
}

variable "app_external_egress_cidrs" {
  description = "CIDR de APIs externas a las que la capa app puede salir por 443 (usa el NAT). Vacío = sin salida a internet."
  type        = list(string)
  default     = []
}

variable "flow_logs_bucket_arn" {
  description = "ARN del bucket de logs (S3) donde se entregan los VPC Flow Logs."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "ARN de la CMK que cifra el log group de Flow Logs."
  type        = string
}

variable "flow_log_retention_days" {
  description = "Retención del log group de Flow Logs."
  type        = number
  default     = 365
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
