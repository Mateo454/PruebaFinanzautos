variable "name_prefix" {
  description = "Prefijo de nombres, por ejemplo fleetsec-prod."
  type        = string
}

variable "account_id" {
  description = "ID de la cuenta AWS."
  type        = string
}

variable "region" {
  description = "Región principal."
  type        = string
}

variable "log_group_prefix" {
  description = "Prefijo de los log groups de ECS; el del servicio es <prefijo>-<servicio>."
  type        = string
}

variable "services" {
  description = "Servicios ECS y los únicos recursos a los que cada uno puede llegar."
  type = map(object({
    ecr_repository_arns = optional(list(string), [])
    secret_arns         = optional(list(string), [])
    secret_kms_key_arns = optional(list(string), [])
    s3_object_arns      = optional(list(string), [])
    s3_kms_key_arns     = optional(list(string), [])
  }))
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
