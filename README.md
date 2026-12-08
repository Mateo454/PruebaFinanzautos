# PruebaFinanzautos

Prueba técnica de Ingeniero de Ciberseguridad sobre el escenario FleetSec S.A.S.: una empresa de telemetría de flotas
(más de 60.000 vehículos) que maneja datos personales bajo la Ley 1581, va camino a ISO 27001 y acaba de recibir una alerta de
credenciales AWS comprometidas con 45,7 GB de tráfico saliente sin explicación.

**Video de sustentación:** _pendiente, enlace de YouTube no listado_

## Qué hay en el repositorio

| Entregable | Dónde | Resumen |
|---|---|---|
| 01. Pipeline DevSecOps | [`.github/workflows/`](.github/workflows/), [`docs/seguridad-pipeline.md`](docs/seguridad-pipeline.md) | SAST, SCA y SBOM (A), DAST autenticado (B), contenedor, IaC y secretos (C), break-glass y tiempos (D) |
| 02. VAPT y remediación | [`vapt-lab/`](vapt-lab/) | Laboratorio propio con los 10 tipos de vulnerabilidad, su corrección, 49 pruebas y el [informe en PDF](vapt-lab/reporte-vapt-claro-evidencias.pdf) con su [resumen ejecutivo](vapt-lab/resumen-ejecutivo-vapt.pdf) |
| 03. Hardening AWS con Terraform | [`terraform-modules/`](terraform-modules/), [`terraform-implementations/`](terraform-implementations/) | Línea base de seguridad en 9 módulos, tres entornos, evidencia de `validate`, `plan` y Checkov, y la [tabla de cumplimiento](terraform-modules/README.md) |
| 04. Detección y respuesta | [`incident-response/`](incident-response/) | IOCs enriquecidos, Threat Intel Set, 4 reglas Sigma, playbook de contención, MITRE, RCA, resumen para el CEO y remediación |
| Decisiones | [`docs/adr/`](docs/adr/) | ADRs de las decisiones clave |

El historial sigue el orden de la prueba, con un commit por paso (`ci(01-a)`, `feat(02)`, `feat(03-a)`, `feat(04-b)`…) y
Conventional Commits. Cada commit desde `ci(01-a)` tiene su ejecución en la pestaña Actions.

**Sobre `modules/security-baseline`.** La prueba pide un módulo con ese nombre. Lo dividí en nueve módulos pequeños, uno por
tema, dentro de `terraform-modules/`, y los uno en `terraform-implementations/fleetsec`, que es la línea base completa. La razón
está en el [ADR 0004](docs/adr/0004-terraform-modulos-por-tema.md).

## Arquitectura de seguridad

### Pipeline

```mermaid
flowchart LR
  dev[Commit local] --> hook[pre-commit<br/>Gitleaks]
  hook --> gh[Push o PR a main]
  gh --> A[A · Semgrep + Trivy fs<br/>SBOM CycloneDX]
  gh --> B[B · ZAP con Bearer JWT<br/>cobertura OpenAPI ≥ 80 %]
  gh --> C[C · Gitleaks · Checkov<br/>tag de imagen · Trivy image]
  B -- MEDIUM --> issue[Issue security/medium]
  C -- CRITICAL --> crit[Issue CRITICAL]
  crit -. break-glass manual .-> env[Environment break-glass<br/>aprobación]
  env --> pr[PR al registro<br/>2 aprobaciones CODEOWNERS]
  A --> gate{Gate de seguridad}
  B --> gate
  C --> gate
  pr --> gate
  gate -- todo en verde --> main[(main)]
```

### Infraestructura objetivo en AWS

```mermaid
flowchart TB
  user[Usuarios CO · PE · US] --> cf[CloudFront + WAF<br/>us-east-1]
  cf --> alb[ALB + WAF<br/>subred public]
  subgraph vpc[VPC en 3 AZs]
    alb --> ecs[ECS Fargate<br/>subred app, sin salida a internet]
    ecs --> rds[(RDS PostgreSQL Multi-AZ<br/>subred data, NACL restrictiva)]
  end
  ecs -. rol de tarea .-> sm[Secrets Manager<br/>rotación 30 días]
  rds -. CMK .-> kms[KMS · una CMK por servicio]
  vpc -- Flow Logs --> logs[(S3 de logs<br/>Object Lock COMPLIANCE)]
  ct[CloudTrail multirregión] --> logs
  ct --> alarms[Metric filters y alarmas]
  gd[GuardDuty] --> sns[SNS · alertas]
  alarms --> sns
  cfg[AWS Config] --> sh[Security Hub<br/>FSBP + CIS 1.4]
  gd --> sh
```

### Estado actual y estado objetivo

El estado actual es el que describe el escenario y que confirmó el incidente del entregable 04. El objetivo junta lo que ya dejan
el pipeline y la línea base de Terraform con lo que falta del plan de remediación.

```mermaid
flowchart LR
  subgraph hoy[Hoy]
    h1[Usuarios IAM con contraseña<br/>y sin MFA]
    h2[Cuentas de servicio con consola<br/>y AdministratorAccess]
    h3[Salida a internet directa<br/>sin filtro de DNS]
    h4[Alertas solo de severidad ≥ 7]
    h5[Imágenes de cualquier registro]
    h6[Sin pipeline de seguridad]
  end
  subgraph objetivo[Objetivo]
    o1[SSO con MFA obligatoria]
    o2[Roles por servicio con mínimo privilegio<br/>SCP contra la escalación]
    o3[Subredes sin salida directa<br/>DNS Firewall]
    o4[Alertas de severidad media en IAM]
    o5[Solo ECR propio, tag fijo<br/>Trivy image]
    o6[SAST · SCA · DAST · IaC · secretos<br/>con gate obligatorio]
  end
  h1 --> o1
  h2 --> o2
  h3 --> o3
  h4 --> o4
  h5 --> o5
  h6 --> o6
```

| Área | Hoy | Objetivo | Qué ya está y qué falta |
|---|---|---|---|
| Identidades | Usuarios IAM con contraseña y sin MFA, y una cuenta de servicio que recibió consola y `AdministratorAccess` | MFA obligatoria, roles por servicio y SCP contra la escalación | El módulo `iam` ya trae la política de contraseñas y roles por servicio sin wildcards. MFA obligatoria y SCP son las acciones P1 #3 y #4 de la [remediación](incident-response/C-playbook/08-remediacion.md) |
| Datos | Una CMK que cualquier administrador puede usar y un bucket abierto a toda la cuenta | CMK por servicio con key policy explícita y bucket limitado a los roles de la app | Los módulos `kms` y `s3` ya cifran con una CMK por servicio. Limitar la key policy y el bucket a roles concretos son las acciones P2 #10 y #11 |
| Red | Salida directa a internet y DNS sin filtro, por donde salieron unos 49 GB | Capa app sin salida, NACL en data, Flow Logs y DNS Firewall | El módulo `vpc` ya deja la capa app sin salida, con NACL y Flow Logs. DNS Firewall es la acción P2 #12 |
| Detección | GuardDuty vio el login a T+00:00, pero solo se notificaba severidad ≥ 7 | Alertas de severidad media en IAM, reglas de comportamiento y Threat Intel Set | Las [reglas Sigma](incident-response/B-sigma/) y el Threat Intel Set ya están. Bajar el umbral del módulo `monitoring` es la acción P1 #5 |
| Desarrollo | Sin controles en el ciclo de vida | Pipeline con gate obligatorio y break-glass auditado | El pipeline ya corre en cada push. Falta proteger `main` con el gate como check requerido |

## Cómo correrlo

Requisitos: Node.js 22, Docker, Terraform 1.10 o superior y Gitleaks. No hace falta una cuenta de AWS.

Activar el hook de Gitleaks una sola vez por clon:

```powershell
git config core.hooksPath .githooks
```

### Todo el entorno con un comando (Docker Compose)

[`docker-compose.yml`](docker-compose.yml) levanta la aplicación del pipeline en `http://127.0.0.1:3000` y el laboratorio VAPT
corregido en `http://127.0.0.1:4000`. Los contenedores corren como usuario sin privilegios, con el sistema de archivos de solo
lectura y sin capabilities, y los puertos solo se publican en la máquina local.

Primero se crea el `.env` con secretos aleatorios. Ese archivo no se versiona:

```powershell
function New-Secreto { $b = New-Object byte[] 36; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b).Replace('+','A').Replace('/','B').Replace('=','') }; "JWT_SECRET=$(New-Secreto)`nADMIN_API_KEY=$(New-Secreto)`nADMIN_PASSWORD=$(New-Secreto)" | Set-Content -Encoding ascii .env
```

Y luego:

```powershell
docker compose up -d --build
```

Para comprobar el laboratorio, por ejemplo con la PoC de V01, que debe responder 400:

```powershell
curl.exe -i -G "http://127.0.0.1:4000/items" --data-urlencode "q=' OR '1'='1"
```

Para apagarlo: `docker compose down`.

### Aplicación del pipeline (`src/`)

Las rutas `/api/items` piden un JWT HS256 firmado con `JWT_SECRET`. Sin esa variable responden 401.

```powershell
npm ci
```
```powershell
$b = New-Object byte[] 48; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $env:JWT_SECRET = [Convert]::ToBase64String($b)
```
```powershell
npm start
```

Queda en `http://localhost:3000`. Con Docker:

```powershell
docker build -t pruebafinanzautos .
```
```powershell
docker run --rm -p 3000:3000 -e JWT_SECRET=$env:JWT_SECRET pruebafinanzautos
```

### Laboratorio VAPT (`vapt-lab/`)

```powershell
cd vapt-lab
```
```powershell
npm ci
```
```powershell
npm test
```

Da 49 pruebas: 48 pasan y 1 se omite en Windows, porque crear enlaces simbólicos pide privilegios. Para levantar el servidor
corregido en el puerto 4000 hacen falta `ADMIN_API_KEY` y `ADMIN_PASSWORD` en el entorno (ver
[`vapt-lab/.env.example`](vapt-lab/.env.example)) y luego `npm start`.

### Terraform

Los pasos para cada entorno, con y sin cuenta de AWS, están en
[`terraform-implementations/README.md`](terraform-implementations/README.md). La evidencia ya generada está en
[`terraform-implementations/fleetsec/evidencias/`](terraform-implementations/fleetsec/evidencias/).

### Respuesta a incidentes

La validación de las reglas Sigma y del Threat Intel Set está en [`incident-response/README.md`](incident-response/README.md#cómo-validar).

### Configuración de GitHub

El break-glass y la protección de `main` se configuran en GitHub, no en el código. Los pasos están en
[`docs/seguridad-pipeline.md`](docs/seguridad-pipeline.md#lo-que-hay-que-configurar-en-github).

## Decisiones (ADRs)

| ADR | Decisión |
|---|---|
| [0001](docs/adr/0001-stack-node-express.md) | Node.js con Express para la aplicación y el laboratorio |
| [0002](docs/adr/0002-semgrep-y-trivy.md) | Semgrep y Trivy en vez de SonarQube y Dependency-Check |
| [0003](docs/adr/0003-break-glass-environment-y-pr.md) | Break-glass en dos pasos: environment de GitHub y PR con dos aprobaciones |
| [0004](docs/adr/0004-terraform-modulos-por-tema.md) | Terraform en módulos por tema y un entorno por cuenta |
| [0005](docs/adr/0005-laboratorio-vapt-propio.md) | Laboratorio VAPT propio en lugar de una aplicación de terceros |
| [0006](docs/adr/0006-threat-intel-set-independiente.md) | Threat Intel Set como Terraform aparte del baseline |

## Reporte de IA

### 9. Herramientas y tareas donde se aplicaron

| Entregable | Tarea | Herramienta | Qué hizo la IA | Cómo se verificó |
|---|---|---|---|---|
| 01 | Workflows de GitHub Actions y scripts de los gates | Claude Code (Claude Opus) | Redactó los workflows A, B y C, las dos reglas propias de Semgrep y los scripts que leen los reportes | Ejecuciones reales en Actions, una por commit desde `ci(01-a)`, y `semgrep --validate` de las reglas propias |
| 02 | Remediación del laboratorio | Claude Code | Propuso las correcciones de V01 a V10 y escribió las pruebas de cada par ataque y flujo legítimo | `npm test` (48 pasan, 1 omitida en Windows) y las PoC con `curl` del informe |
| 03 | Módulos de Terraform | Claude Code | Escribió los módulos y la implementación de tres entornos | `terraform validate`, `plan` de los tres entornos y Checkov, guardados en `evidencias/`. En la revisión apareció un error (punto 10) |
| 04 | Enriquecimiento de la IP | Claude Code | Escribió y ejecutó las consultas PowerShell a RIPEstat, ipinfo, Shodan InternetDB, GreyNoise Community, AlienVault OTX, Onionoo y la lista de salidas de Tor, sin claves de API | Respuestas guardadas sin editar en `incident-response/A-iocs/fuentes/` y cruce entre fuentes |
| 04 | Datos de GuardDuty | Claude Code | Leyó la documentación de AWS: cuotas de listas, reactivación tras cambios y severidad de `ConsoleLoginSuccess.B` (media) y `DNSDataExfiltration` (alta) | Cita y enlace en cada documento. La severidad media es la base del RCA |
| 04 | Reglas Sigma | Claude Code | Redactó las 4 reglas, con la correlación de la regla 4 y la ventana horaria con `eventTime\|re` | `sigma check` y `sigma convert` (sigma-cli 4.1.2) en Docker |
| 04 | Threat Intel Set en Terraform | Claude Code | Escribió el Terraform que lee el TXT, valida las IPs y reactiva el set cuando cambia la lista | `validate` y `plan` sin cuenta, prueba negativa con `10.0.2.45` y Checkov |
| 04 | Playbook de contención | Claude Code | Redactó los comandos AWS CLI y sus rollback | Parámetros comprobados con `aws <comando> help` de la AWS CLI 2.34.38. **Ningún comando se ejecutó contra una cuenta real** |
| 04 | MITRE, RCA y remediación | Claude Code | Borradores a partir de la línea de tiempo | IDs de técnicas comprobados contra los datos ATT&CK de pySigma y cada conclusión revisada contra la evidencia |
| 04 | Resumen ejecutivo | Claude Code con docx-js | Generó el `.docx` | Conteo de páginas en Word (1 página) y revisión visual |

### 10. Error generado por la IA y cómo se detectó

**El error: la IA concluyó que la IP atacante no era un nodo de Tor.**

Para comprobar si `185.220.101.22` era un nodo de salida, la IA descargó la lista oficial de Tor y buscó la IP con
`$respuesta.Content -split "\n" -contains $ip`. El resultado fue `False`, y la IA lo reportó como «no está en la lista».

En Windows PowerShell 5.1, esa respuesta llega como **un arreglo de bytes**, no como texto. El `-split` operó sobre los números
de los bytes: el «archivo» tenía 18.179 «líneas», que eran en realidad los 18.179 bytes. La búsqueda nunca podía dar `True`.

**Por qué importaba.** Ese falso negativo contradecía el enunciado, y me habría llevado a escribir «el enunciado se equivoca, no
es Tor» en el enriquecimiento. Eso cambia el análisis. Si no fuera Tor, la IP se podría atribuir a un actor concreto y bloquearla
serviría de algo. Siendo Tor, bloquearla sola no sirve.

**Cómo lo detecté.** Comparando fuentes. Shodan devolvía la etiqueta `tor` y el hostname `berlin01.tor-exit.artikel10.org`, y
Onionoo mostraba cuatro relays de salida activos con esa IP. Eran tres fuentes contra una, así que revisé la que no cuadraba en vez
de aceptar la conclusión. El tipo de dato (`System.Byte[]`) y una lista de «18.179 líneas», cuando la lista de salidas de Tor tiene
alrededor de mil, confirmaron el error.

**Corrección.** Decodificar los bytes como UTF-8 antes de buscar. Así la lista tiene 1.282 IPs y la búsqueda da `True`. La
versión corregida, con la advertencia, está en
[enriquecimiento.md](incident-response/A-iocs/enriquecimiento.md#cómo-repetir-la-consulta).

**Lección.** Un resultado negativo de una herramienta no es prueba de ausencia. En threat intelligence, un falso negativo es
peor que un falso positivo, porque nadie lo revisa.

**Otros errores corregidos durante el trabajo:**

- **Rol de ECS sin permiso para bajar imágenes.** La implementación de Terraform nunca le pasaba los repositorios de ECR al
  módulo `iam`, así que el rol de ejecución solo podía pedir el token de ECR. `validate`, `plan` y Checkov pasaban, pero en una
  cuenta real las tareas no habrían arrancado. Lo encontré al revisar el código módulo por módulo, y ahora el ARN del repositorio
  sale de la URI de cada imagen.
- **ATT&CK desactualizado.** La IA etiquetó de memoria la regla Sigma 2 con `attack.defense-evasion` y `attack.t1562.008`, y
  `sigma check` las rechazó, porque en la versión actual de ATT&CK esa táctica se dividió y la técnica pasó a T1685.002. En el
  mapeo dejé T1562.008, que es lo que pide v14, y en la regla usé la etiqueta actual.
- **Llave de AWS falsa con formato real.** Para el `plan` sin cuenta, la IA puso en el provider una llave de relleno con formato
  de access key real (`AKIA` + 16 caracteres). Checkov la marcó (`CKV_AWS_41`) y el escáner de secretos del pipeline también lo
  habría hecho. Además, acostumbra al equipo a ignorar las alertas de secretos. La cambié por `mock-access-key`.
- **Sintaxis Sigma inválida.** El primer borrador de la regla 3 usaba `1 of a, b, c`, que no existe en Sigma. Lo cambié a
  `1 of sqli_*` antes de validar.
- **Un rollback que no habría funcionado.** El borrador del rollback del paso 4 tenía `--groups (Get-Content ...) -split "\s+"`.
  En PowerShell, el `-split` fuera del paréntesis le llega a la AWS CLI como texto y el comando falla justo cuando más se necesita.

### 11. Tareas que no delegaría a la IA sin supervisión

*(máximo 150 palabras)*

No le dejaría a la IA las **acciones de contención en producción**, como revocar credenciales o aislar instancias. Son difíciles
de revertir y la IA no conoce el impacto de cortar un servicio en plena operación. Tampoco las **decisiones legales**, como el
reporte a la SIC, que tienen consecuencias regulatorias y necesitan un responsable con nombre propio. Ni la **atribución ni las
conclusiones del RCA**, porque la IA escribe una hipótesis con la misma seguridad que un hecho y ese error termina en un informe
al CEO. Ni la **cadena de custodia**, porque la evidencia pierde valor si nadie puede dar fe de cómo se manejó. Ni los
**umbrales de detección**, porque una regla mal ajustada no da error, solo deja de alertar. En este ejercicio la IA concluyó que
la IP no era Tor, y solo comparar fuentes lo destapó.

## Desafíos y próximos pasos

### Desafíos

- **Sin cuenta de AWS.** Todo el Terraform se probó con `plan` en modo offline. Eso confirma la sintaxis, las dependencias y los
  controles que ve Checkov, pero no los errores que solo salen al aplicar. El bug de permisos de ECR es un ejemplo, porque
  pasaba todas las validaciones.
- **V02 sin evidencia «antes».** El laboratorio original no validaba tokens, así que no había un JWT `alg:none` que explotar. Lo
  agregué ya con la defensa aplicada, y está explicado en el informe VAPT.
- **Enriquecimiento sin claves de API.** VirusTotal y AbuseIPDB piden clave y no las usé. Las demás fuentes bastaron para
  confirmar que la IP es Tor, pero ninguna confirma el ASN del enunciado (AS213151).
- **Dos aprobadores con pocas personas.** GitHub no cuenta la aprobación del autor de un PR, así que con dos revisores y uno de
  ellos como autor nunca se juntan dos aprobaciones. Para que el break-glass funcione de verdad hace falta un tercer revisor o un
  equipo en `CODEOWNERS`.

### Próximos pasos

1. Sumar un segundo revisor real en `CODEOWNERS`, para que el PR del break-glass pueda juntar dos aprobaciones sin bypass.
2. Escanear también la imagen del laboratorio con Trivy, que hoy solo se construye para la demo con Docker Compose.
3. Hacer configurable la retención de los log groups de WAF, ECS y CloudTrail, que hoy es de 365 días en todos los entornos.
4. Activar el registro de consultas en RDS (`log_statement`), que hoy solo registra conexiones.
5. Ejecutar el plan de remediación del incidente, empezando por las tres acciones P1 que lo habrían cortado en sus primeros
   30 minutos: MFA, SCP contra la escalación y alertas de severidad media.
