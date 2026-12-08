# A. Indicadores de compromiso (IOCs)

Incidente FleetPay. El ataque empezó a T+00:00 y la alerta llegó a T+02:00. El escenario no da la hora real de T, así que todas
las horas son relativas. Lo primero en la investigación es fijarla con el `eventTime` del `ConsoleLogin` en CloudTrail.

## Red

| IOC | Tipo | Dónde aparece | Qué es | Confianza |
|---|---|---|---|---|
| `185.220.101.22` | IPv4 pública | GuardDuty T+00:00 (login de consola); VPC Flow Logs T+01:10 (destino :443) | Nodo de salida de Tor (ver [enriquecimiento](enriquecimiento.md)). Es a la vez el origen del acceso y el destino de la exfiltración | Alta |
| `10.0.2.45` | IPv4 privada | VPC Flow Logs T+01:10 (origen, puerto efímero 39201) | Host interno comprometido que envía los datos. Probablemente la instancia `i-0abc1234def56789`; confirmar con `aws ec2 describe-network-interfaces --filters Name=addresses.private-ip-address,Values=10.0.2.45` | Alta (host víctima, no atacante) |
| `185.220.101.22:443` | IP:puerto | VPC Flow Logs | Canal de exfiltración por HTTPS hacia la misma IP de Tor | Alta |
| Consultas DNS anómalas desde `i-0abc1234def56789` | Comportamiento | GuardDuty T+01:50 `Trojan:EC2/DNSDataExfiltration` | Segundo canal de exfiltración, codificando datos en consultas DNS | Alta |

`10.0.2.45` **no** va en el Threat Intel Set porque es la víctima, y esa IP privada puede existir en otras VPC. Esa máquina se
aísla en el paso 4 del playbook.

## Identidades y recursos de AWS

| IOC | Tipo | Dónde aparece | Qué pasó |
|---|---|---|---|
| Identidad del `ConsoleLogin` inicial | Usuario IAM (sin nombre en el escenario) | GuardDuty T+00:00 | Acceso inicial desde Tor. Ya tenía permisos de IAM. Se obtiene de `userIdentity.arn` del evento |
| `svc-monitoring` | Usuario IAM de servicio | CloudTrail T+00:15 y T+00:22 | Recibe contraseña de consola (`CreateLoginProfile`) y `AdministratorAccess` (`AttachUserPolicy`). Persistencia y escalación |
| `arn:aws:iam::aws:policy/AdministratorAccess` | Política administrada | CloudTrail T+00:22 | Política adjuntada al usuario de servicio |
| `fleetpay-prod-drivers` | Bucket S3 | CloudTrail T+00:35 | 387 `GetObject` en 8 minutos, 45,7 GB |
| `prod-data-key` | CMK de KMS | CloudTrail T+00:58 | 12 `kms:Decrypt` |
| `i-0abc1234def56789` | Instancia EC2 | GuardDuty T+01:50 | Exfiltración por DNS |
| `docker.io/attacker/exfil:latest` | Imagen de contenedor | CloudTrail T+01:40 (`ecs:RegisterTaskDefinition`) | Imagen pública de Docker Hub registrada en producción. La etiqueta `:latest` puede cambiar, así que el IOC que hay que guardar es el digest `sha256:`, que sale de la task definition o de `ecs describe-tasks` (`containers[].imageDigest`) |
| Task definition registrada a T+01:40 | Recurso ECS | CloudTrail | Familia y revisión en `responseElements.taskDefinition.taskDefinitionArn` |

## Hallazgos de GuardDuty

| Tipo | Hora | Recurso |
|---|---|---|
| `UnauthorizedAccess:IAMUser/ConsoleLoginSuccess.B` | T+00:00 | Identidad del login inicial |
| `Trojan:EC2/DNSDataExfiltration` | T+01:50 | `i-0abc1234def56789` |

## Patrones de comportamiento

| Patrón | Cálculo | Por qué es anómalo |
|---|---|---|
| Velocidad de lectura en S3 | 387 llamadas / 8 min ≈ **48 GetObject por minuto** | Una persona no lee a ese ritmo. Es una descarga automatizada |
| Volumen de S3 | 45,7 GB / 480 s ≈ **95 MB/s**, unos 118 MB por objeto | Bajaron objetos grandes completos, no consultas puntuales |
| Volumen saliente de red | ~49 GB / 38 min ≈ **21 MB/s (≈172 Mbit/s)** sostenidos | Salida masiva hacia una sola IP externa |
| Rapidez de la escalación | Login → `AdministratorAccess` en **22 minutos** | El atacante conocía la cuenta o actuaba con un guion |
| Cadena completa | Acceso → persistencia → escalación → colección → descifrado → exfiltración → despliegue → antiforense en **1 h 50 min** | Operación planificada, no exploración oportunista |
| Uso de anonimización | Login y exfiltración desde un nodo de salida de Tor | Oculta el origen real |
| Antiforense | `cloudtrail:DeleteTrail` a T+01:45 (bloqueado por SCP) | El atacante intentó borrar su rastro al final |
| Horario | No se sabe, porque el escenario usa T relativo | Si T cae entre 00:00 y 06:00 UTC, la regla Sigma 1 lo marca |

## Dos rutas de salida, no una

El volumen de S3 (45,7 GB) y el de red (~49 GB) se parecen, pero salen de fuentes distintas, así que no los sumo ni los doy por
iguales. Hay dos hipótesis y una consulta de CloudTrail las separa:

1. **Preparación en la instancia y salida por ella.** Los `GetObject` salen de `10.0.2.45` (o de un endpoint de VPC) y luego la
   instancia envía los datos a Tor. Los ~49 GB serían los 45,7 GB más sobrecarga de TLS y otros archivos. Encaja con que la
   exfiltración de red empieza a T+01:10, después de la lectura y del descifrado.
2. **Descarga directa.** Los `GetObject` salen de `185.220.101.22` con las credenciales de `svc-monitoring`, y la instancia
   exfiltra otro conjunto de datos. El total expuesto sería cercano a 95 GB.

Lo que decide es de dónde salieron los 387 `GetObject`, según su `sourceIPAddress` y `vpcEndpointId`. La consulta está en
[../C-playbook/06-rca.md](../C-playbook/06-rca.md). Mientras no se confirme, el informe al CEO usa el peor caso.
