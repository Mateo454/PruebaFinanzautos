variable "name" {
  description = "Nombre de la ACL, por ejemplo fleetsec-prod-alb."
  type        = string
}

variable "scope" {
  description = "REGIONAL (ALB) o CLOUDFRONT (debe crearse en us-east-1)."
  type        = string

  validation {
    condition     = contains(["REGIONAL", "CLOUDFRONT"], var.scope)
    error_message = "scope debe ser REGIONAL o CLOUDFRONT."
  }
}

variable "allowed_countries" {
  description = "Países permitidos (ISO 3166-1 alfa-2)."
  type        = list(string)
  default     = ["CO", "PE", "US"]
}

variable "exception_ips" {
  description = "CIDR IPv4 de VPN corporativas que saltan solo la geo-restricción (nunca las reglas de ataque)."
  type        = list(string)
  default     = []
}

variable "rate_limit" {
  description = "Solicitudes por IP en la ventana de 5 minutos, solo sobre auth_path_prefix."
  type        = number
  default     = 1000
}

variable "auth_path_prefix" {
  description = "Prefijo de ruta del endpoint de autenticación."
  type        = string
  default     = "/auth"
}

variable "common_rules_in_count" {
  description = "Reglas de AWSManagedRulesCommonRuleSet que quedan en COUNT (el resto, en BLOCK). Justificadas en el README."
  type        = list(string)
  default     = ["SizeRestrictions_BODY", "NoUserAgent_HEADER"]
}

variable "log_kms_key_arn" {
  description = "CMK que cifra el log group del WAF (en la misma región que la ACL)."
  type        = string
}

variable "associate_resource_arns" {
  description = "ARN de los ALB a los que se asocia la ACL (solo REGIONAL)."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
