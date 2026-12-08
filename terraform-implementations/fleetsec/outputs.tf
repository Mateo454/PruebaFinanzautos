output "vpc_id" {
  value = module.vpc.vpc_id
}

output "subnet_cidrs" {
  description = "CIDR de cada capa, en el orden de las AZs."
  value       = module.vpc.subnet_cidrs
}

output "nat_public_ip" {
  description = "IP fija de salida (la única que verán los terceros)."
  value       = module.vpc.nat_public_ip
}

output "alb_dns_name" {
  value = module.ecs_alb.alb_dns_name
}

output "cloudfront_domain" {
  value = module.cdn.domain_name
}

output "rds_endpoint" {
  value = module.rds.endpoint
}

output "alerts_topic_arn" {
  value = module.monitoring.alerts_topic_arn
}
