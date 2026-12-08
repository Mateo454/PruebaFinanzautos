output "threat_intel_set_id" {
  description = "ID del Threat Intel Set en GuardDuty."
  value       = aws_guardduty_threatintelset.iocs.threat_intel_set_id
}

output "ubicacion" {
  description = "Ubicación S3 de la lista que lee GuardDuty."
  value       = aws_guardduty_threatintelset.iocs.location
}

output "ips_cargadas" {
  description = "IPs y CIDR incluidos en la lista."
  value       = local.ips
}
