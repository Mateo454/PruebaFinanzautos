# terraform-modules — línea base de seguridad FleetSec

Módulos pequeños y reutilizables, uno por tema. Los usa
[`../terraform-implementations/fleetsec`](../terraform-implementations/fleetsec), que es donde se corre `plan`.

| Módulo | Qué crea |
|---|---|
| `kms` | CMK por servicio (rds, s3, ecs, logs), rotación a 365 días, key policy sin `Principal "*"` |
| `vpc` | VPC `/16` en 3 AZs con capas public / app / data, 1 NAT con IP elástica, NACL de data, Flow Logs a S3 y CloudWatch, security groups |
| `s3` | Block Public Access de cuenta; bucket de datos (SSE-KMS, versionado, Glacier a 180 d); bucket de logs (Object Lock COMPLIANCE); bucket de logs del ALB |
| `iam` | Política de contraseñas (14 / 90 d / 24) y roles ECS de ejecución y de tarea por servicio, sin wildcards |
| `rds` | PostgreSQL Multi-AZ, CMK, sin endpoint público, backups 7 d, `ssl` y `log_connections`, secreto con rotación a 30 d |
| `ecs-alb` | ALB (HTTP→HTTPS), cluster Fargate y servicios; el secreto entra por el rol, no por variables |
| `waf` | WAF v2 reutilizable (REGIONAL o CLOUDFRONT): geo, rate limit de `/auth`, SQLi, KnownBadInputs, Common |
| `cdn` | CloudFront delante del ALB con la ACL de WAF y cabeceras de seguridad |
| `monitoring` | CloudTrail multirregión con 4 alarmas, AWS Config (7 reglas), GuardDuty en las regiones que se le pasen (17 en staging y prod), Security Hub (FSBP y CIS 1.4) |

## Direccionamiento de red

Ejemplo con la VPC de prod, `10.20.0.0/16`, en tres AZs (dev usa `10.10.0.0/16` y staging `10.30.0.0/16`).
Todos los CIDR salen de `cidrsubnet()`, ninguno está escrito a mano.

| Capa | AZ a | AZ b | AZ c | IPs útiles por subred | Salida a internet |
|---|---|---|---|---|---|
| public | `10.20.0.0/24` | `10.20.1.0/24` | `10.20.2.0/24` | 251 | Internet Gateway |
| app | `10.20.16.0/22` | `10.20.20.0/22` | `10.20.24.0/22` | 1.019 | El único NAT |
| data | `10.20.64.0/24` | `10.20.65.0/24` | `10.20.66.0/24` | 251 | Ninguna |

- Hay un solo NAT Gateway, en la AZ a, con IP elástica. Toda la salida a internet usa esa IP fija (output `nat_public_ip`).
- Es un riesgo asumido: si cae la AZ a, las tareas de b y c solo pierden las llamadas a APIs externas. ECR, logs, secretos, KMS, STS y S3 llegan por VPC endpoints y siguen funcionando.
- La capa app solo puede salir por 443 hacia los endpoints y S3, y por 5432 hacia RDS. Para llamar a una API externa por el NAT hay que poner su CIDR en `app_external_egress_cidrs`. Sin eso el NAT existe, pero ninguna tarea sale por él.
- La NACL de data solo deja entrar el 5432 desde los CIDR de app y los puertos altos entre subredes data, que usa la réplica Multi-AZ. Todo lo demás se rechaza.

## Excepciones y límites

Cada una también está en el código como `#checkov:skip`, con su motivo.

| Tema | Por qué es así |
|---|---|
| `ecr:GetAuthorizationToken` con `Resource "*"` | La acción no admite otro recurso. Es la única con comodín |
| Logs del ALB en un bucket SSE-S3 | El ALB no puede escribir en buckets cifrados con KMS |
| Claves de acceso de root | Terraform no puede crearlas ni borrarlas. Las vigila la regla de Config `iam-root-access-key-check` y la alarma de uso de root |
| Object Lock COMPLIANCE | No se puede acortar ni desactivar, ni siquiera con root. La retención la fija `object_lock_retention_days` en cada entorno (365 días en prod) |
| Alertas GuardDuty HIGH+ | La regla de EventBridge y el SNS están en la región principal; los hallazgos de otras regiones quedan en GuardDuty/Security Hub |
| Access logs de S3 en el bucket de datos | S3 no puede entregarlos a un bucket con KMS. Los accesos se auditan con eventos de datos de CloudTrail |
| Rotación del secreto de RDS | La hace RDS, sin Lambda propia. El código solo fija el plazo de 30 días |
| Security Hub ≥ 80 % | Es una medida de la cuenta en funcionamiento. FSBP y CIS 1.4 quedan configurados, pero el puntaje no se puede medir sin cuenta |

## Tabla de cumplimiento

**PASS** quiere decir que está en el código y pasó `validate`, `plan` y `checkov`. **FAIL**, que no se cumple.
**N/A**, que Terraform no puede gestionarlo y hay un control compensatorio. No es una medición sobre una cuenta real.
El mapeo a la Ley 1581 de 2012 es orientativo y conviene revisarlo con el oficial de protección de datos.

| # | Control | CIS AWS v1.4 | ISO 27001:2022 | Ley 1581 | Estado | Dónde |
|---|---|---|---|---|---|---|
| 1 | Sin claves de acceso de root activas | 1.4 | A.8.2 | Art. 17 lit. d | N/A (Config `iam-root-access-key-check`) | `monitoring` |
| 2 | MFA en root | 1.5 | A.8.5 | Art. 17 lit. d | N/A (Config `root-account-mfa-enabled`) | `monitoring` |
| 3 | Contraseñas: 14 caracteres, 24 sin reutilizar, rotación 90 d | 1.8, 1.9 | A.5.17 | Art. 4 lit. g | PASS | `iam` |
| 4 | Buckets cifrados con CMK | 2.1.1 | A.8.24 | Art. 4 lit. g | PASS | `s3`, `kms` |
| 5 | Solo TLS en S3 y Block Public Access | 2.1.2, 2.1.5 | A.8.20 | Art. 4 lit. g | PASS | `s3` |
| 6 | RDS cifrado, sin acceso público | 2.3.1 | A.8.24 | Art. 4 lit. g | PASS | `rds` |
| 7 | CloudTrail multirregión con validación de archivos y KMS | 3.1, 3.2, 3.7 | A.8.15 | Art. 17 lit. d | PASS | `monitoring` |
| 8 | CloudTrail integrado con CloudWatch Logs | 3.4 | A.8.16 | Art. 17 lit. d | PASS | `monitoring` |
| 9 | Access logging en el bucket de CloudTrail | 3.6 | A.8.15 | Art. 17 lit. d | FAIL (el bucket de logs no se registra a sí mismo; compensa Object Lock) | `s3` |
| 10 | AWS Config habilitado | 3.5 | A.8.9 | Art. 17 lit. d | PASS | `monitoring` |
| 11 | Rotación anual de las CMK | 3.8 | A.8.24 | Art. 4 lit. g | PASS | `kms` |
| 12 | VPC Flow Logs | 3.9 | A.8.15 | Art. 17 lit. d | PASS | `vpc` |
| 13 | Alarmas: root, cambios IAM, cambios de SG, rotación KMS | 4.3, 4.4, 4.10, 4.7 | A.8.16 | Art. 17 lit. d | PASS | `monitoring` |
| 14 | Sin ingreso 0.0.0.0/0 a puertos de administración (NACL y SG) | 5.1, 5.2 | A.8.22 | Art. 4 lit. g | PASS | `vpc` |
| 15 | SG por defecto sin reglas | 5.3 | A.8.20 | Art. 4 lit. g | PASS | `vpc` |
| 16 | Segregación en 3 capas, data sin internet | — | A.8.22 | Art. 4 lit. g | PASS | `vpc` |
| 17 | Backups de RDS a 7 días y Multi-AZ | — | A.8.13 | Art. 4 lit. g | PASS | `rds` |
| 18 | Credencial de RDS en Secrets Manager con rotación a 30 d | — | A.5.17 | Art. 4 lit. g | PASS | `rds` |
| 19 | Detección de amenazas (GuardDuty en 17 regiones, S3 y malware) | — | A.8.16 | Art. 17 lit. d | PASS | `monitoring` |
| 20 | WAF: SQLi, entradas maliciosas, rate limit, geo | — | A.8.23, A.8.26 | Art. 4 lit. g | PASS | `waf` |

## WAF: BLOCK frente a COUNT

`AWSManagedRulesSQLiRuleSet`, `AWSManagedRulesKnownBadInputsRuleSet`, la geo-restricción y el rate limit siempre bloquean.
`AWSManagedRulesCommonRuleSet` también bloquea, salvo dos reglas que quedan en COUNT hasta medir los falsos positivos:

| Regla | Acción | Por qué |
|---|---|---|
| `SizeRestrictions_BODY` | COUNT | La telemetría de la flota y las cargas de archivos pueden pasar de los 8 KB que revisa la regla. Hay que vigilarla y pasarla a BLOCK con una excepción por ruta |
| `NoUserAgent_HEADER` | COUNT | Algunos equipos embebidos y dispositivos de vehículos no envían `User-Agent`. Pasa a BLOCK cuando se confirme que ningún cliente legítimo lo omite |
| Las otras 20 (`UserAgent_BadBots_HEADER`, `SizeRestrictions_QUERYSTRING`, `SizeRestrictions_Cookie_HEADER`, `SizeRestrictions_URIPATH`, `EC2MetaDataSSRF_*`, `GenericLFI_*`, `RestrictedExtensions_*`, `GenericRFI_*`, `CrossSiteScripting_*`) | BLOCK | Cubren ataques sin uso legítimo en una API: SSRF a metadatos, inclusión de archivos, XSS y extensiones peligrosas |

El rate limit es de 1.000 solicitudes por IP cada 5 minutos y solo cuenta las rutas que empiezan por `/auth` (`auth_path_prefix`).
Las reglas se evalúan en este orden: geo (1), rate limit (2), KnownBadInputs (10), SQLi (20) y Common (30).

## Geo-restricción: Colombia, Perú y Estados Unidos

La ACL responde 403 a todo tráfico cuya IP no se ubique en CO, PE o US. Aplica tanto en CloudFront como en el ALB.

Qué pasa con quien usa VPN:
- Una VPN que sale por CO, PE o US pasa sin problema.
- Una VPN que sale por otro país queda bloqueada, aunque la persona esté en Colombia.
- La geolocalización por IP no es exacta. Algunas IP móviles o de proveedores pequeños pueden aparecer en otro país.

Cómo se manejan las excepciones:
1. Las IP de salida de las VPN corporativas van en `vpn_exception_cidrs`. Esa lista se salta **solo** la regla geográfica; esos usuarios siguen pasando por SQLi, KnownBadInputs, Common y el rate limit.
2. A quien viaja se le da una excepción temporal por IP, pedida por pull request, con aprobador y fecha de retiro.
3. Para encontrar falsos positivos, busca en los logs del WAF (`aws-waf-logs-*`) las solicitudes con `terminatingRuleId = geo-restriccion`.
4. Para cambiar los países basta con editar `waf_allowed_countries` en el `valores.tfvars` de cada entorno. No hay que tocar nada más.
