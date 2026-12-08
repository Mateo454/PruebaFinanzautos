# 5. Mapeo MITRE ATT&CK v14

Diez técnicas, en el orden en que aparecen en el incidente. Los IDs son los de **ATT&CK v14** (Enterprise, matriz IaaS), como pide
el ejercicio.

| # | ID (v14) | Táctica | Técnica | Manifestación en este incidente | Control de mitigación |
|---|---|---|---|---|---|
| 1 | T1078.004 | Initial Access, Persistence | Valid Accounts: Cloud Accounts | `ConsoleLogin` exitoso con credenciales válidas de un usuario IAM, desde Tor (T+00:00) | MFA obligatoria para todo acceso de consola (M1032); SSO con IAM Identity Center en lugar de usuarios IAM; acceso condicional por origen |
| 2 | T1090.003 | Command and Control | Proxy: Multi-hop Proxy | El login y la exfiltración usan el nodo de salida de Tor `185.220.101.22` | Denegar orígenes Tor en la consola y la API (condición `aws:SourceIp` o acceso condicional del IdP); WAF con `AWSManagedRulesAnonymousIpList` (M1037) |
| 3 | T1098.001 | Persistence | Account Manipulation: Additional Cloud Credentials | `iam:CreateLoginProfile` da contraseña de consola a `svc-monitoring` (T+00:15) | SCP que niega `iam:CreateLoginProfile` sobre usuarios de servicio (etiqueta `tipo=servicio`); alerta en CloudTrail; inventario de cuentas de servicio sin uso (M1026) |
| 4 | T1098.003 | Privilege Escalation, Persistence | Account Manipulation: Additional Cloud Roles | `iam:AttachUserPolicy` de `AdministratorAccess` a `svc-monitoring` (T+00:22) | SCP que niega adjuntar `AdministratorAccess` a usuarios; permission boundaries obligatorios; regla Sigma 1 (M1026, M1018) |
| 5 | T1530 | Collection | Data from Cloud Storage | 387 `s3:GetObject` en 8 minutos sobre `fleetpay-prod-drivers`, 45,7 GB (T+00:35), y 12 `kms:Decrypt` sobre `prod-data-key` (T+00:58) para leer los datos cifrados | Política del bucket limitada a los roles de la aplicación; política de la CMK que no se herede de `AdministratorAccess`; Macie; regla Sigma 4 (M1022, M1041) |
| 6 | T1048.002 | Exfiltration | Exfiltration Over Alternative Protocol: Asymmetric Encrypted Non-C2 Protocol | ~49 GB por HTTPS desde `10.0.2.45` hacia `185.220.101.22:443` durante 38 minutos (T+01:10) | Salida de la VPC solo por proxy o Network Firewall con lista de dominios permitidos; sin salida directa a internet desde subredes de datos (M1037, M1031) |
| 7 | T1048.003 | Exfiltration | Exfiltration Over Alternative Protocol: Exfiltration Over Unencrypted Non-C2 Protocol | Exfiltración codificada en consultas DNS desde `i-0abc1234def56789` (GuardDuty `Trojan:EC2/DNSDataExfiltration`, T+01:50) | Route 53 Resolver DNS Firewall con lista de dominios permitidos; alerta por volumen de consultas DNS por instancia (M1037) |
| 8 | T1610 | Defense Evasion, Execution | Deploy Container | `ecs:RegisterTaskDefinition` con `docker.io/attacker/exfil:latest` en producción (T+01:40) | SCP o política de IAM que solo permita imágenes de los repositorios ECR propios; firma de imágenes y verificación antes del despliegue (M1047, M1045) |
| 9 | T1562.008 | Defense Evasion | Impair Defenses: Disable Cloud Logs | `cloudtrail:DeleteTrail` a T+01:45, **bloqueado por un SCP** | Ya funcionó gracias al SCP que niega `DeleteTrail`, `StopLogging` y `UpdateTrail`. Faltan un trail de organización con los logs en una cuenta de seguridad aparte y la regla Sigma 2 (M1022) |
| 10 | T1552.005 | Credential Access | Unsecured Credentials: Cloud Instance Metadata API | **Hipótesis.** Si la instancia fue comprometida, sus credenciales de rol se pueden sacar por IMDS y usar fuera de ella. Se confirma buscando llamadas con el rol de la instancia desde IPs externas | IMDSv2 obligatorio con `hop limit` 1; GuardDuty `InstanceCredentialExfiltration`; revocar sesiones del rol en la contención (M1026) |

La fila 10 es una hipótesis. Las otras nueve tienen evidencia directa en la línea de tiempo.

## Cambio de versión: T1562.008

ATT&CK v14 es de 2023. En la versión actual, que es la que usa sigma-cli 4.1.2 para validar (datos ATT&CK 20.1), la táctica
Defense Evasion se dividió en **Stealth** y **Defense Impairment**, y la técnica de la fila 9 pasó a ser
**T1685.002, Disable or Modify Cloud Log**.

- Aquí uso **T1562.008**, porque el ejercicio pide v14.
- En la regla Sigma 2 uso **T1685.002**, porque `sigma check` rechaza la etiqueta de v14.

Las dos describen lo mismo. La regla Sigma lo aclara en su descripción y enlaza las dos versiones.

## Cadena en la matriz

```
Initial Access   T1078.004  login con credenciales válidas, vía Tor (T1090.003)
Persistence      T1098.001  contraseña nueva a svc-monitoring
Priv. Escalation T1098.003  AdministratorAccess a svc-monitoring
Collection       T1530      387 GetObject + 12 kms:Decrypt
Execution        T1610      contenedor del atacante en ECS
Exfiltration     T1048.002  HTTPS a Tor  ·  T1048.003  DNS
Defense Evasion  T1562.008  DeleteTrail (bloqueado)
```
