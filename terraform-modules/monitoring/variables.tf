variable "name_prefix" {
  description = "Prefijo de nombres, por ejemplo fleetsec-prod."
  type        = string
}

variable "account_id" {
  description = "ID de la cuenta AWS."
  type        = string
}

variable "region" {
  description = "Región principal (CloudTrail, Config, Security Hub y alertas)."
  type        = string
}

variable "logs_bucket_id" {
  description = "Bucket de logs con Object Lock (destino de CloudTrail y Config)."
  type        = string
}

variable "logs_bucket_arn" {
  type = string
}

variable "data_bucket_arn" {
  description = "Bucket de datos: sus accesos a objetos se registran como eventos de datos de CloudTrail."
  type        = string
}

variable "logs_kms_key_arn" {
  description = "CMK de logs: cifra el trail, los log groups, Config y el tema SNS."
  type        = string
}

variable "alert_emails" {
  description = "Correos suscritos al tema de alertas (cada uno debe confirmar la suscripción)."
  type        = list(string)
  default     = []
}

variable "guardduty_regions" {
  description = "Regiones donde se habilita GuardDuty (las regiones comerciales activas por defecto)."
  type        = list(string)
  default = [
    "us-east-1", "us-east-2", "us-west-1", "us-west-2", "ca-central-1", "sa-east-1",
    "eu-west-1", "eu-west-2", "eu-west-3", "eu-central-1", "eu-north-1",
    "ap-south-1", "ap-northeast-1", "ap-northeast-2", "ap-northeast-3", "ap-southeast-1", "ap-southeast-2",
  ]
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
