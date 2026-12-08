output "endpoint" {
  value = aws_db_instance.this.endpoint
}

output "instance_id" {
  value = aws_db_instance.this.id
}

output "secret_arn" {
  description = "ARN del secreto con la credencial maestra (rotación cada 30 días)."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}
