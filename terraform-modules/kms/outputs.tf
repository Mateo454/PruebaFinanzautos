output "key_arns" {
  description = "ARN de cada CMK, por nombre."
  value       = { for k, v in aws_kms_key.this : k => v.arn }
}

output "key_ids" {
  description = "ID de cada CMK, por nombre."
  value       = { for k, v in aws_kms_key.this : k => v.key_id }
}
