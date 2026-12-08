# Sube threat-intel-set.txt a S3 y lo registra como Threat Intel Set en GuardDuty.
# GuardDuty solo genera hallazgos con esta lista, no bloquea. Para bloquear está el playbook de contención.

locals {
  # Una IP o CIDR por línea. Las líneas vacías y las que empiezan con # no cuentan.
  ips = [for l in split("\n", replace(file(var.ioc_file), "\r", "")) : trimspace(l) if trimspace(l) != "" && !startswith(trimspace(l), "#")]

  ips_invalidas = [for c in local.ips : c if !can(cidrhost(strcontains(c, "/") ? c : "${c}/32", 0))]
  ips_privadas  = [for c in local.ips : c if can(regex("^(10\\.|127\\.|169\\.254\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.)", c))]

  contenido = "${join("\n", local.ips)}\n"

  # GuardDuty no vuelve a leer el archivo si cambia y la ubicación sigue igual.
  # Con el hash en el nombre, cada lista nueva queda en otra ruta y el set se actualiza en el mismo apply.
  key = "guardduty/threat-intel/${var.incident_id}-${substr(sha256(local.contenido), 0, 12)}.txt"
}

data "aws_guardduty_detector" "this" {
  count = var.detector_id == null ? 1 : 0
}

resource "aws_s3_object" "lista" {
  #checkov:skip=CKV_AWS_186:Son IPs públicas de atacantes, nada sensible. Con SSE-S3 no hace falta darle kms:Decrypt al rol de GuardDuty.
  bucket                 = var.bucket_name
  key                    = local.key
  content                = local.contenido
  content_type           = "text/plain"
  server_side_encryption = "AES256"
  checksum_algorithm     = "SHA256" # S3 lo exige si el bucket tiene Object Lock

  lifecycle {
    precondition {
      condition     = length(local.ips) > 0
      error_message = "El archivo de IOCs está vacío."
    }
    precondition {
      condition     = length(local.ips_invalidas) == 0
      error_message = "Hay líneas que no son una IPv4 ni un CIDR válido: ${join(", ", local.ips_invalidas)}"
    }
    # Con una IP privada en la lista, GuardDuty alertaría por tráfico normal de cualquier VPC que use ese rango.
    precondition {
      condition     = length(local.ips_privadas) == 0
      error_message = "El Threat Intel Set solo admite IPs públicas. Los hosts internos comprometidos se aíslan, no se listan: ${join(", ", local.ips_privadas)}"
    }
  }
}

resource "aws_guardduty_threatintelset" "iocs" {
  detector_id = coalesce(var.detector_id, try(data.aws_guardduty_detector.this[0].id, null))
  name        = "${var.incident_id}-iocs"
  format      = "TXT"
  location    = "https://s3.amazonaws.com/${aws_s3_object.lista.bucket}/${aws_s3_object.lista.key}"
  activate    = true
}
