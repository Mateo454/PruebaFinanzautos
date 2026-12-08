# Respuesta a incidente: breach activo en FleetPay

El ataque empezó a T+00:00 y la alerta llegó a T+02:00. En ese tiempo hubo acceso por consola desde Tor, escalación con un
usuario de servicio, descarga de 45,7 GB de S3, exfiltración por HTTPS y DNS, un contenedor del atacante en producción y un
intento de borrar CloudTrail.

## Entregables

| Punto | Archivo | Qué contiene |
|---|---|---|
| A | [A-iocs/iocs.md](A-iocs/iocs.md) | Todos los indicadores: IPs, identidades, recursos, imagen, hallazgos y patrones de comportamiento (volumen, velocidad, horario) |
| A | [A-iocs/enriquecimiento.md](A-iocs/enriquecimiento.md) | Geolocalización, ASN, Tor, Shodan, GreyNoise y OTX de `185.220.101.22`; respuestas originales en [`fuentes/`](A-iocs/fuentes/) |
| A | [A-iocs/threat-intel-set.txt](A-iocs/threat-intel-set.txt) | Lista para GuardDuty, una IP por línea |
| A | [A-iocs/cargar-threat-intel-set.md](A-iocs/cargar-threat-intel-set.md) | Carga por AWS CLI y por Terraform, con rollback |
| A | [A-iocs/terraform/](A-iocs/terraform/) | Terraform independiente que lee `threat-intel-set.txt` y crea el Threat Intel Set; con `validate`, `plan` y Checkov |
| B | [B-sigma/](B-sigma/) | 4 reglas Sigma y su validación en [`evidencia/`](B-sigma/evidencia/) |
| C.4 | [C-playbook/04-contencion.md](C-playbook/04-contencion.md) | Contención con comandos AWS CLI exactos y rollback por paso |
| C.5 | [C-playbook/05-mitre-attack.md](C-playbook/05-mitre-attack.md) | 10 técnicas de ATT&CK v14 con manifestación y mitigación |
| C.6 | [C-playbook/06-rca.md](C-playbook/06-rca.md) | Vector inicial, recorrido del ataque y por qué fallaron los controles |
| C.7 | [C-playbook/07-resumen-ejecutivo.docx](C-playbook/07-resumen-ejecutivo.docx) | Una página para el CEO, sin tecnicismos, con Ley 1581 |
| C.8 | [C-playbook/08-remediacion.md](C-playbook/08-remediacion.md) | 20 acciones P1/P2/P3 con esfuerzo y responsable |

El Terraform del Threat Intel Set va aparte y no toca el baseline del punto 03 (`terraform-modules` y
`terraform-implementations`). El RCA sí revisa ese baseline, porque tiene el mismo umbral de alertas que falló en este incidente.

## Hallazgos clave

1. **La alerta existió desde T+00:00.** `ConsoleLoginSuccess.B` es de severidad media según AWS y solo se notificaba la
   severidad ≥ 7, así que la primera alerta alta llegó a T+01:50. El baseline de FleetSec tiene el mismo umbral, y corregirlo es
   la acción P1 #5.
2. **La IP es un nodo de salida de Tor real**, con 4 relays activos en AS60729. Ninguna fuente confirma el ASN del enunciado (AS213151).
3. **El SCP fue el único control preventivo que funcionó**, y gracias a él hay línea de tiempo.
4. **Hay dos canales de salida.** Una consulta de CloudTrail dice si los 45,7 GB y los ~49 GB son la misma copia o si son unos
   95 GB en total. Mientras tanto, el informe al CEO usa el peor caso.

## Cómo validar

Reglas Sigma (Docker, sin instalar nada):

```powershell
docker run --rm -v "${PWD}\B-sigma:/rules:ro" python:3.12-slim sh -c "pip install -q sigma-cli pysigma-backend-splunk && sigma check /rules && sigma convert -t splunk --without-pipeline /rules/*.yml"
```

Debe mostrar `Found 0 errors, 0 condition errors and 0 issues` y la conversión a SPL de las cuatro reglas, incluida la
correlación de la regla 4. La salida completa está en [`B-sigma/evidencia/`](B-sigma/evidencia/sigma-check-y-conversion-splunk.txt).

Terraform del Threat Intel Set, desde `A-iocs\terraform`:

```powershell
terraform init
```
```powershell
terraform plan "-var-file=iocs.tfvars"
```

`validate` pasa, el plan muestra `Plan: 2 to add` y Checkov no reporta fallos. Si la lista tiene `10.0.2.45` o una línea que no
es una IP, el `plan` falla antes de subir nada. Las salidas están en [`A-iocs/terraform/evidencia/`](A-iocs/terraform/evidencia/).

---

# Reporte de IA

## 9. Herramientas y tareas donde se aplicaron

| Tarea | Herramienta de IA | Qué hizo la IA | Cómo se verificó |
|---|---|---|---|
| Enriquecimiento de la IP | Claude Code (Claude Opus) | Escribió y ejecutó las consultas PowerShell a RIPEstat, ipinfo, Shodan InternetDB, GreyNoise Community, AlienVault OTX, Onionoo y la lista de salidas de Tor, sin claves de API | Respuestas guardadas sin editar en `A-iocs/fuentes/`; cruce entre fuentes (así apareció el error del punto 10) |
| Datos de GuardDuty | Claude Code | Leyó la documentación de AWS: cuotas de listas, reactivación tras cambios, severidad de `ConsoleLoginSuccess.B` (media) y de `DNSDataExfiltration` (alta) | Cita y enlace en cada documento. La severidad media es la base del RCA |
| Reglas Sigma | Claude Code | Redactó las 4 reglas, incluida la correlación de la regla 4 y la ventana horaria con `eventTime\|re` | `sigma check` y `sigma convert` (sigma-cli 4.1.2) en Docker |
| Threat Intel Set en Terraform | Claude Code | Escribió el Terraform independiente que lee el TXT, valida las IPs y reactiva el set cuando cambia la lista | `terraform validate` y `plan` offline, prueba negativa con `10.0.2.45` y Checkov en Docker (que encontró el error de la llave falsa, punto 10) |
| Playbook de contención | Claude Code | Redactó los comandos AWS CLI y sus rollback | Nombres de parámetros comprobados con `aws <comando> help` de la AWS CLI 2.34.38 instalada (`lock-snapshot`, `detach-instances`, `update-threat-intel-set`, etc.). **Ningún comando se ejecutó contra una cuenta real** |
| MITRE, RCA, remediación | Claude Code | Borradores a partir de la línea de tiempo | IDs de técnicas comprobados contra los datos ATT&CK de pySigma; revisión de cada conclusión contra la evidencia |
| Resumen ejecutivo | Claude Code + docx-js | Generó el `.docx` | Conteo de páginas en Microsoft Word (1 página) y revisión visual del PDF |

## 10. Error generado por la IA y cómo se detectó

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
versión corregida, con la advertencia, está en [enriquecimiento.md](A-iocs/enriquecimiento.md#cómo-repetir-la-consulta).

**Lección.** Un resultado negativo de una herramienta no es prueba de ausencia. En threat intelligence, un falso negativo es
peor que un falso positivo, porque nadie lo revisa.

**Otros errores corregidos durante el trabajo:**

- **ATT&CK desactualizado.** La IA etiquetó de memoria la regla 2 con `attack.defense-evasion` y `attack.t1562.008`, y
  `sigma check` las rechazó, porque en la versión actual de ATT&CK esa táctica se dividió y la técnica pasó a T1685.002. En el
  mapeo dejé T1562.008, que es lo que pide v14, y en la regla usé la etiqueta actual.
- **Llave de AWS falsa con formato real.** Para el `plan` sin cuenta, la IA puso en el provider una llave de relleno con formato
  de access key real (`AKIA` + 16 caracteres). Checkov la marcó (`CKV_AWS_41`) y el escáner de secretos del pipeline también lo
  habría hecho. Además, acostumbra al equipo a ignorar las alertas de secretos. La cambié por `mock-access-key`, el mismo valor
  que ya usaba el baseline.
- **Sintaxis Sigma inválida.** El primer borrador de la regla 3 usaba `1 of a, b, c`, que no existe en Sigma. Lo cambié a
  `1 of sqli_*` antes de validar.
- **Un rollback que no habría funcionado.** El borrador del rollback del paso 4 tenía `--groups (Get-Content ...) -split "\s+"`.
  En PowerShell, el `-split` fuera del paréntesis le llega a la AWS CLI como texto y el comando falla justo cuando más se necesita.
  Lo corregí al revisarlo.

## 11. Tareas que no delegaría a la IA sin supervisión

*(máximo 150 palabras)*

No le dejaría a la IA las **acciones de contención en producción**, como revocar credenciales o aislar instancias. Son difíciles
de revertir y la IA no conoce el impacto de cortar un servicio en plena operación. Tampoco las **decisiones legales**, como el
reporte a la SIC, que tienen consecuencias regulatorias y necesitan un responsable con nombre propio. Ni la **atribución ni las
conclusiones del RCA**, porque la IA escribe una hipótesis con la misma seguridad que un hecho y ese error termina en un informe
al CEO. Ni la **cadena de custodia**, porque la evidencia pierde valor si nadie puede dar fe de cómo se manejó. Ni los
**umbrales de detección**, porque una regla mal ajustada no da error, solo deja de alertar. En este ejercicio la IA concluyó que
la IP no era Tor, y solo comparar fuentes lo destapó.
