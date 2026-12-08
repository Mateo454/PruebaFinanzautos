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

El reporte de IA (puntos 9 a 11) está en el [README principal](../README.md#reporte-de-ia), junto con el del resto de la prueba.
