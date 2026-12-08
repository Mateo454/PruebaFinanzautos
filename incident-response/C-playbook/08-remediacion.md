# 8. Plan de remediación post-incidente

- **P1** cierra el camino que usó el atacante. Va en los primeros 7 días.
- **P2** reduce el daño si vuelve a pasar. Va en 30 días.
- **P3** sube la madurez del programa. Va en 90 días.

El esfuerzo está en días-persona de trabajo efectivo, sin contar aprobaciones. La columna «FleetSec» dice si el baseline de
Terraform del repositorio ya lo cubre.

## P1: primeros 7 días

| # | Acción | Cierra | Esfuerzo | Responsable | FleetSec |
|---|---|---|---|---|---|
| 1 | Rotar todas las credenciales que pudo ver el atacante: contraseñas y llaves de usuarios IAM, secretos de Secrets Manager que lean los roles comprometidos y credenciales de bases de datos | Persistencia con credenciales robadas | 2 d | DevSecOps + dueños de cada sistema | — |
| 2 | Buscar y eliminar otra persistencia: usuarios, llaves, roles, políticas de confianza, funciones Lambda, grants de KMS y task definitions creados desde T+00:00 | Puertas traseras no vistas | 2 d | DevSecOps (IR) | — |
| 3 | MFA obligatoria para todo usuario IAM con consola, con política que niega todo sin `aws:MultiFactorAuthPresent` | Vector inicial | 1 d | DevSecOps | Parcial. La regla de Config `mfa-enabled-for-iam-console-access` lo detecta, pero no lo obliga |
| 4 | SCP que niega adjuntar `AdministratorAccess` (y `*:*`) a usuarios IAM, y crear `LoginProfile` en cuentas etiquetadas como de servicio | Escalación (T+00:15, T+00:22) | 1 d | DevSecOps + Plataforma (organización) | No |
| 5 | Notificar hallazgos de GuardDuty de severidad media de las familias `UnauthorizedAccess:IAMUser`, `PrivilegeEscalation`, `Persistence` y `CredentialAccess`, no solo los ≥ 7. Guardia con llamada, no solo correo | Las 2 horas sin respuesta | 0,5 d | DevSecOps + SOC | Sí, pero hay que ajustarlo, porque el módulo `monitoring` filtra `severity >= 7` |
| 6 | Reconstruir la instancia `i-0abc1234def56789` desde una imagen limpia, sin reutilizarla | Host comprometido | 1 d | Plataforma | — |
| 7 | Evaluación legal del incidente y reporte a la SIC dentro de los 15 días hábiles; notificación a los conductores afectados si legal lo determina | Obligación Ley 1581 | 3 d | Legal + Oficial de protección de datos + DevSecOps | — |

## P2: 30 días

| # | Acción | Cierra | Esfuerzo | Responsable | FleetSec |
|---|---|---|---|---|---|
| 8 | Migrar el acceso humano a IAM Identity Center con el IdP corporativo (SSO + MFA + acceso condicional) y eliminar contraseñas de usuarios IAM | Credenciales de larga vida | 10 d | DevSecOps + TI corporativa | No |
| 9 | Convertir las cuentas de servicio (`svc-*`) en roles; borrar las que no tengan uso en 90 días | Cuentas dormidas como puerta trasera | 5 d | Plataforma + equipos dueños | Sí para la aplicación, que usa roles de tarea en ECS |
| 10 | Política de bucket en `fleetpay-prod-drivers`: solo los roles de la aplicación y solo desde el endpoint de VPC (`aws:SourceVpce`) | Lectura masiva por identidades no previstas | 2 d | DevSecOps + Desarrollo | Parcial. El bucket de datos exige TLS, pero no restringe identidades |
| 11 | Política de la CMK `prod-data-key` que nombre explícitamente los roles que pueden descifrar, sin delegar a IAM; condición `kms:ViaService` | Descifrado con cualquier identidad administradora | 2 d | DevSecOps | Parcial. El módulo `kms` delega en la cuenta |
| 12 | Control de salida: subredes privadas sin ruta directa a internet; Network Firewall o proxy con lista de dominios permitidos; Route 53 Resolver DNS Firewall | Exfiltración por HTTPS y por DNS | 8 d | Plataforma + Redes | Parcial. La app no tiene salida a internet por defecto (`app_external_egress_cidrs = []`), pero falta DNS Firewall |
| 13 | Solo imágenes de ECR propio: SCP o política de IAM que condicione `ecs:RegisterTaskDefinition`, más firma y verificación de imágenes en el pipeline | Contenedor del atacante en producción | 5 d | DevSecOps + Plataforma | No |
| 14 | IMDSv2 obligatorio con `hop limit` 1 en todas las instancias, más regla de Config que lo vigile | Robo de credenciales del rol de instancia | 1 d | Plataforma | No (FleetSec usa Fargate) |
| 15 | Cargar las reglas Sigma 1 a 4 en el SIEM y probarlas con los logs reales de este incidente | Detección por comportamiento, no por IP | 3 d | SOC + DevSecOps | — |

## P3: 90 días

| # | Acción | Cierra | Esfuerzo | Responsable | FleetSec |
|---|---|---|---|---|---|
| 16 | Trail de organización y logs en una cuenta de seguridad separada, con Object Lock | Antiforense desde la cuenta de producción | 5 d | DevSecOps + Plataforma | Parcial. Hay un trail multirregión con Object Lock, pero en la misma cuenta |
| 17 | Amazon Macie sobre los buckets con datos personales, para saber qué hay en cada uno | Alcance de futuros incidentes | 3 d | DevSecOps + Datos | No |
| 18 | Ejercicio de mesa (*tabletop*) con este escenario, con Legal y Comunicaciones; medir el tiempo de detección a contención | Tiempo de respuesta | 2 d | DevSecOps + Dirección | — |
| 19 | Revisión trimestral de accesos: usuarios, roles y permisos sin uso (IAM Access Analyzer) | Acumulación de privilegios | 2 d por trimestre | DevSecOps | No |
| 20 | Bloquear el acceso de consola desde Tor y redes de anonimización en el IdP y en las políticas de IAM | Uso de Tor para entrar | 1 d | DevSecOps | No |

## Resumen

| Prioridad | Acciones | Esfuerzo total |
|---|---|---|
| P1 | 7 | ≈ 10,5 días-persona |
| P2 | 8 | ≈ 36 días-persona |
| P3 | 5 | ≈ 13 días-persona más 2 por trimestre |

Lo que más reduce el riesgo por día invertido: **3, 4 y 5** (MFA, SCP contra la escalación y notificar hallazgos de severidad
media). Las tres juntas toman unos 2,5 días y habrían detenido o cortado este ataque en sus primeros 30 minutos.
