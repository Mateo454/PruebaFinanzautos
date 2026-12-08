variable "region" {
  description = "Región del detector de GuardDuty. Cada región necesita su propia lista."
  type        = string
}

variable "offline_mode" {
  description = "Con true se puede correr validate y plan sin cuenta AWS. Con una cuenta real va en false."
  type        = bool
}

variable "incident_id" {
  description = "Identificador del incidente. Aparece en los nombres y en las etiquetas."
  type        = string
}

variable "ioc_file" {
  description = "TXT con una IP o CIDR por línea. Ignora las líneas vacías y las que empiezan con #."
  type        = string
}

variable "bucket_name" {
  description = "Bucket que ya existe y tiene versionado, por ejemplo el de artefactos de seguridad."
  type        = string
}

variable "detector_id" {
  description = "ID del detector de GuardDuty. Si se deja en null, Terraform lo busca en la cuenta."
  type        = string
  default     = null
}
