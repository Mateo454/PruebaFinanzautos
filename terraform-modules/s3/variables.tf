variable "name_prefix" {
  description = "Prefijo de nombres, por ejemplo fleetsec-prod."
  type        = string
}

variable "account_id" {
  description = "ID de la cuenta AWS. Entra en el nombre de los buckets (únicos a nivel global) y en las políticas."
  type        = string
}

variable "s3_kms_key_arn" {
  description = "CMK que cifra el bucket de datos."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "CMK que cifra el bucket de logs."
  type        = string
}

variable "glacier_after_days" {
  description = "Días antes de pasar los objetos a Glacier."
  type        = number
  default     = 180
}

variable "noncurrent_expire_days" {
  description = "Días que se conservan las versiones no vigentes del bucket de datos."
  type        = number
  default     = 365
}

variable "object_lock_retention_days" {
  description = "Retención COMPLIANCE del bucket de logs. COMPLIANCE no se puede acortar ni desactivar, ni siquiera con root."
  type        = number
  default     = 365
}

variable "alb_logs_expire_days" {
  description = "Días que se conservan los access logs del ALB."
  type        = number
  default     = 90
}

variable "elb_account_id" {
  description = "Cuenta de AWS que entrega los logs del ELB en la región (127311923021 = us-east-1)."
  type        = string
  default     = "127311923021"
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
