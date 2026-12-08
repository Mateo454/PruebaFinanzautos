# 0004. Terraform en módulos por tema y un entorno por cuenta

- **Estado:** aceptada
- **Fecha:** 2026-12-07

## Contexto

El punto 03 pide un módulo `modules/security-baseline` que modele la infraestructura segura de FleetSec. Un solo módulo con IAM,
KMS, S3, VPC, RDS, ECS, WAF, CloudFront y monitoreo sería muy grande para revisar y no se podría reutilizar por partes. Además,
CloudFront y su WAF tienen que vivir en us-east-1, mientras el resto va en us-east-2.

## Decisión

- **Nueve módulos pequeños** en `terraform-modules/`, uno por tema: `kms`, `s3`, `vpc`, `iam`, `rds`, `ecs-alb`, `waf`, `cdn` y
  `monitoring`.
- **La línea base completa** es `terraform-implementations/fleetsec`, que los une. Cumple el papel de `security-baseline`.
- **Mismo código para dev, staging y prod.** Solo cambian `environments/<entorno>/valores.tfvars` y el backend de estado, y
  cada entorno va en su propia cuenta de AWS.
- **Plan sin cuenta.** Con `offline_mode = true` el provider usa llaves de relleno y no valida contra AWS, para poder entregar
  `validate`, `plan` y Checkov sin una cuenta real.

## Consecuencias

- Cada módulo se revisa y se prueba por separado, y el módulo `waf` sirve tanto para el ALB como para CloudFront.
- El nombre no coincide con el del enunciado. El README principal lo explica.
- No hay ningún archivo de valores que se cargue solo. Si alguien olvida el `-var-file` o el `init` del entorno, Terraform falla
  en vez de planear el entorno equivocado.
- El `plan` sin cuenta no detecta errores que solo aparecen al aplicar. Así pasó con los permisos de ECR del rol de ejecución, que
  se corrigieron al revisar el código.
