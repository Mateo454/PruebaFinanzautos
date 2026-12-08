variable "name_prefix" {
  description = "Prefijo de nombres, por ejemplo fleetsec-prod."
  type        = string
}

variable "subnet_ids" {
  description = "Subredes de la capa data."
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group de RDS (solo admite 5432 desde la capa app)."
  type        = string
}

variable "kms_key_arn" {
  description = "CMK de RDS: cifra el disco, Performance Insights y el secreto."
  type        = string
}

variable "engine_version" {
  description = "Versión de PostgreSQL. Solo la mayor deja que RDS elija la menor vigente."
  type        = string
  default     = "16"
}

variable "parameter_group_family" {
  description = "Familia del parameter group; debe coincidir con la versión mayor."
  type        = string
  default     = "postgres16"
}

variable "instance_class" {
  description = "Clase de instancia."
  type        = string
  default     = "db.t4g.large"
}

variable "allocated_storage" {
  description = "Almacenamiento inicial en GiB."
  type        = number
  default     = 100
}

variable "max_allocated_storage" {
  description = "Tope del autoescalado de almacenamiento en GiB."
  type        = number
  default     = 500
}

variable "db_name" {
  description = "Nombre de la base inicial."
  type        = string
  default     = "fleetsec"
}

variable "master_username" {
  description = "Usuario maestro. La contraseña la genera y rota RDS en Secrets Manager."
  type        = string
  default     = "fleetsec_admin"
}

variable "tags" {
  description = "Etiquetas comunes."
  type        = map(string)
  default     = {}
}
