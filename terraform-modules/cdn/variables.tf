variable "name_prefix" {
  type = string
}

variable "origin_domain_name" {
  description = "Nombre DNS del origen (alias del ALB) cubierto por el certificado del listener HTTPS."
  type        = string
}

variable "acm_certificate_arn" {
  description = "Certificado ACM en us-east-1 para los alias de la distribución."
  type        = string
}

variable "aliases" {
  description = "Nombres de dominio de la distribución."
  type        = list(string)
}

variable "web_acl_arn" {
  description = "ACL de WAF con scope CLOUDFRONT."
  type        = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
