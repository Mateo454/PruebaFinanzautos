output "vpc_id" {
  value = aws_vpc.this.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "app_subnet_ids" {
  value = aws_subnet.app[*].id
}

output "data_subnet_ids" {
  value = aws_subnet.data[*].id
}

output "subnet_cidrs" {
  description = "CIDR por capa, en el orden de las AZs."
  value = {
    public = local.public_cidrs
    app    = local.app_cidrs
    data   = local.data_cidrs
  }
}

output "nat_public_ip" {
  description = "IP pública fija de salida (para listas blancas de terceros)."
  value       = aws_eip.nat.public_ip
}

output "alb_security_group_id" {
  value = aws_security_group.alb.id
}

output "app_security_group_id" {
  value = aws_security_group.app.id
}

output "rds_security_group_id" {
  value = aws_security_group.rds.id
}
