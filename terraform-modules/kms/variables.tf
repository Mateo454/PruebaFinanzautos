variable "name_prefix" {
  description = "Prefijo de nombres, por ejemplo fleetsec-prod."
  type        = string
}

variable "account_id" {
  description = "ID de la cuenta AWS (12 dígitos). Se recibe como variable para que el plan no consulte la API."
  type        = string
}

variable "region" {
  description = "Región principal."
  type        = string
}

variable "keys" {
  description = "CMK a crear: una por servicio. service_principals son servicios de AWS que usan la llave directamente."
  type = map(object({
    description        = string
    service_principals = optional(list(string), [])
    cloudwatch_logs    = optional(bool, false)
  }))
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
