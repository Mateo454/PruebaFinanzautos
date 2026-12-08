# 6. Análisis de causa raíz (RCA)

Es un análisis **preliminar**, hecho con la línea de tiempo que había a T+02:00. En cada conclusión digo si es un hecho o una
hipótesis, y qué dato la confirma o la descarta.

## 1. Vector inicial

La hipótesis principal es que le robaron la contraseña de consola a un usuario IAM que podía administrar IAM y no tenía MFA.

Por qué creo que es la más probable:

1. **El hallazgo lo dice.** Según la documentación de GuardDuty, `ConsoleLoginSuccess.B` significa *varios logins de consola
   exitosos del mismo usuario IAM, casi al mismo tiempo, desde ubicaciones geográficas distintas*. O sea, el usuario legítimo y
   el atacante estaban usando la misma credencial a la vez. No es una cuenta abandonada sino una credencial en uso que se filtró.
2. **No hubo reconocimiento ni escalación previa.** Lo primero que hace, a los 15 minutos, ya es `iam:CreateLoginProfile`. La
   identidad tenía permisos de IAM desde el principio, y el atacante sabía qué cuenta de servicio usar.
3. **Entró con contraseña, no con llaves.** Un login de consola usa usuario y contraseña, y con MFA una contraseña robada no
   habría bastado. La excepción sería un phishing que robe también el código en tiempo real, y eso se aclara con el primer dato
   de la tabla de abajo.

**Cómo confirmarla:**

| Dato | Dónde | Qué esperar si la hipótesis es cierta |
|---|---|---|
| `additionalEventData.MFAUsed` del `ConsoleLogin` | CloudTrail (`us-east-1`) | `No` |
| Logins fallidos del mismo usuario en los días previos | CloudTrail, `ConsoleLogin` con `errorMessage: Failed authentication` | Si hay muchos y desde muchas IPs, fue relleno de credenciales. Si no, fue un robo directo (phishing o malware en el equipo) |
| IPs y horarios habituales del usuario | CloudTrail de los últimos 90 días | Un login desde su ubicación normal cerca de T+00:00 (eso causa el `.B`) |
| Correo del usuario en filtraciones públicas | Have I Been Pwned o el EDR del equipo | Contraseña reutilizada o malware *infostealer* |

**Otras hipótesis y por qué pesan menos:**

- **Inyección SQL en la aplicación** (motivo de la regla Sigma 3). Una aplicación no guarda contraseñas de consola de AWS, y la
  primera acción del atacante es un login de consola, no una llamada desde la aplicación. Se descarta revisando los logs de la
  aplicación con la regla 3 en las 72 horas previas.
- **Llaves de acceso filtradas en un repositorio o pipeline.** Con llaves no se entra a la consola. Solo explicaría el caso si el
  atacante hubiera usado esas llaves para cambiar la contraseña del usuario antes de T+00:00. Se descarta buscando
  `UpdateLoginProfile` o `CreateLoginProfile` sobre ese usuario antes de T.

## 2. Recorrido del ataque

| Hora | Fase | Qué hizo | Evidencia |
|---|---|---|---|
| T+00:00 | Acceso inicial | Entra a la consola con la credencial robada, desde Tor | GuardDuty `ConsoleLoginSuccess.B` |
| T+00:15 | Persistencia | Da contraseña de consola a `svc-monitoring`, una cuenta que nadie vigila | CloudTrail `CreateLoginProfile` |
| T+00:22 | Escalación | Le adjunta `AdministratorAccess` | CloudTrail `AttachUserPolicy` |
| T+00:35 | Colección | Descarga 45,7 GB del bucket de conductores en 8 minutos | CloudTrail, eventos de datos de S3 |
| T+00:58 | Colección | Descifra con la CMK de producción | CloudTrail `kms:Decrypt` × 12 |
| T+01:10 | Exfiltración | Envía ~49 GB desde un host interno a la IP de Tor por 443 | VPC Flow Logs |
| T+01:40 | Ejecución | Registra una task definition con su propia imagen de Docker Hub | CloudTrail `RegisterTaskDefinition` |
| T+01:45 | Antiforense | Intenta borrar el trail. Lo bloquea el SCP | CloudTrail `DeleteTrail` con `AccessDenied` |
| T+01:50 | Exfiltración | Saca datos por DNS desde la instancia | GuardDuty `DNSDataExfiltration` |
| T+02:00 | — | El equipo recibe la alerta | — |

**Lo que falta saber**, porque cambia el alcance del daño:

- **Cómo llegó el atacante a `10.0.2.45`.** La línea de tiempo no muestra ese paso. Con `AdministratorAccess` pudo usar SSM
  (`ssm:SendCommand` o `StartSession`), cambiar el `UserData`, o ser la propia tarea ECS si usa red `awsvpc`. Se busca en
  CloudTrail entre T+00:22 y T+01:10.
- **Si los 45,7 GB y los ~49 GB son los mismos datos.** Lo decide el `sourceIPAddress` de los 387 `GetObject`. En Athena, sobre
  la tabla de CloudTrail:

```sql
SELECT sourceipaddress, vpcendpointid, count(*) AS llamadas,
       min(eventtime) AS primera, max(eventtime) AS ultima
FROM cloudtrail_logs
WHERE eventsource = 's3.amazonaws.com'
  AND eventname = 'GetObject'
  AND json_extract_scalar(requestparameters, '$.bucketName') = 'fleetpay-prod-drivers'
  AND useridentity.username = 'svc-monitoring'
GROUP BY sourceipaddress, vpcendpointid;
```

  Si el origen es `10.0.2.45` o un endpoint de VPC, los datos pasaron por la instancia y salieron por ella, y es una sola copia.
  Si es `185.220.101.22`, salieron directo y la instancia sacó otra cosa: serían dos conjuntos, unos 95 GB.

## 3. Por qué fallaron los controles

| Control | ¿Existía? | Qué pasó | Causa raíz |
|---|---|---|---|
| MFA en la consola | No para este usuario | Una contraseña bastó para entrar | No hay una política que exija MFA a todos los usuarios IAM ni un SCP que lo obligue |
| Usuarios IAM con contraseña | Sí, era el modelo de acceso | El acceso humano depende de contraseñas de larga vida | No se migró a SSO (IAM Identity Center) con el IdP corporativo |
| Cuentas de servicio | `svc-monitoring` existía, sin uso visible | Recibió contraseña y permisos de administrador sin que nada lo impidiera | Las cuentas de servicio son usuarios IAM comunes y nada les impide tener consola. Debieron ser roles |
| Separación de privilegios | No | Un solo usuario podía crear contraseñas y adjuntar `AdministratorAccess` | Sin permission boundaries ni SCP contra la escalación |
| Cifrado con KMS | Sí | No sirvió, porque el atacante descifró con la misma CMK | La política de la llave confía en la cuenta, así que cualquier identidad con `kms:*` por IAM, incluido `AdministratorAccess`, puede usarla. El cifrado protege contra el robo físico de discos, no contra una identidad con permisos |
| Política del bucket | Probablemente abierta a toda la cuenta | Un usuario no previsto leyó 45,7 GB | El bucket no restringe a los roles de la aplicación ni a un endpoint de VPC |
| Control de salida de red | No | 49 GB salieron a una IP de Tor por 443, y datos por DNS | Salida directa a internet desde la subred; sin proxy, sin Network Firewall y sin DNS Firewall |
| Origen de las imágenes | No | Producción aceptó una imagen pública de Docker Hub | No hay una política que limite las task definitions a ECR propio ni verificación de firma |
| **Detección** | **Sí, y funcionó** | GuardDuty detectó el login a T+00:00 | — |
| **Respuesta** | **No llegó a tiempo** | Nadie actuó durante 2 horas | `ConsoleLoginSuccess.B` es de severidad **media**. El enrutamiento de alertas solo envía severidad **≥ 7 (alta)**, igual que el baseline de FleetSec. La primera alerta alta fue `DNSDataExfiltration`, a T+01:50, cuando los datos ya habían salido |
| **SCP contra antiforense** | **Sí, y funcionó** | Bloqueó `DeleteTrail` | Gracias a esto hay línea de tiempo |
| **Eventos de datos de S3** | **Sí, y funcionó** | Quedaron los 387 `GetObject` | Gracias a esto se puede medir el alcance |

**Causa raíz en una frase:** una credencial humana sin MFA tenía permisos de IAM suficientes para crear un administrador nuevo,
y la alerta que lo detectó a tiempo no llegó a nadie porque su severidad estaba por debajo del umbral de notificación.

**Lo que esto dice del baseline de FleetSec.** Su módulo `monitoring` tiene el mismo umbral (`severity >= 7`). Este incidente
muestra que también hay que notificar los hallazgos de severidad media de tipo `UnauthorizedAccess:IAMUser/*`,
`PrivilegeEscalation:*` y `Persistence:*`. Quedó como P1 en el plan de remediación.
