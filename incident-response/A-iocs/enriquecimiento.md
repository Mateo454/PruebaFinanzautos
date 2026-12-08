# Enriquecimiento de `185.220.101.22`

Lo consulté el **7 de diciembre de 2026, hacia las 17:16 UTC**, solo con fuentes públicas que no piden clave de API. Las
respuestas sin editar están en [`fuentes/`](fuentes/). La reputación de una IP cambia rápido, así que conviene repetir la
consulta antes de usarla para otra decisión.

## Resultado

| Atributo | Valor | Fuente |
|---|---|---|
| Geolocalización | Alemania. Berlín según ipinfo; Brandenburg an der Havel según MaxMind GeoLite (vía RIPEstat) | ipinfo, RIPEstat `maxmind-geo-lite` |
| ASN | **AS60729**, Stiftung Erneuerbare Freiheit (operador de Tor «TORSERVERS-NET») | RIPEstat `prefix-overview` (prefijo anunciado `185.220.101.0/24`), ipinfo |
| Bloque y titular | `185.220.101.0/27`, netname `ARTIKEL10`, mantenido por `ZWIEBELFREUNDE`, asignado el 2021-08-19 | RIPEstat `whois` |
| Hostname inverso | `berlin01.tor-exit.artikel10.org` | Shodan InternetDB, ipinfo |
| Tor | **Nodo de salida activo.** Aparece en la lista oficial de salidas (1.282 IPs en la consulta). Onionoo muestra 4 relays de salida con esa IP (`artikel10ber85` a `artikel10ber88`), en ejecución, con banderas Exit, Fast, Running, Stable y Valid, vistos desde 2024-01-01 | check.torproject.org `torbulkexitlist`, Onionoo |
| Puertos expuestos | 80, 443, 9001, 9002 (nginx, certificado autofirmado); etiquetas `tor` y `self-signed`; sin CVE listados | Shodan InternetDB |
| Reputación | GreyNoise: **malicious**, `noise: true` (escanea internet de forma masiva), visto por última vez el 2026-12-07 | GreyNoise Community API |
| Presencia en feeds | **AlienVault OTX: 50 pulsos**, entre ellos «Anonymization_Network» (diarios), honeypots T-Pot y «Webscanners» | OTX `indicators/IPv4/general` |
| VirusTotal | **No consultado.** La API pide clave. Se puede revisar a mano en https://www.virustotal.com/gui/ip-address/185.220.101.22 | — |
| AbuseIPDB | **No consultado.** La API pide clave y la página pública rechaza consultas automáticas (HTTP 403). Se puede revisar a mano en https://www.abuseipdb.com/check/185.220.101.22 | — |
| MISP | **No consultado.** No hay una instancia de MISP disponible, así que OTX hace de feed comunitario | — |

## Discrepancia con el escenario

El escenario dice **AS 213151**. Ninguna fuente lo confirma:

| Fuente | ASN que reporta |
|---|---|
| RIPEstat (datos de enrutamiento actuales) | AS60729 |
| ipinfo | AS60729 |
| Onionoo (Tor Project) | AS60729 |
| AlienVault OTX | AS208294 (dato histórico: el bloque de Tor cambió de operador) |
| Enunciado | AS213151 |

Me quedo con **AS60729**, que es lo que muestran hoy los datos de enrutamiento. El caso de OTX muestra que un feed puede
clasificar bien una IP y aun así tener metadatos viejos.

## Qué significa para la respuesta

- **La IP no identifica al atacante.** Es un nodo de salida de Tor compartido por miles de usuarios. La geolocalización en Alemania
  dice dónde está el servidor de Tor, no dónde está la persona.
- **Bloquear solo esta IP sirve de poco.** El atacante cambia de nodo de salida en minutos. Es el IOC que menos le cuesta cambiar,
  la base de la Pirámide del Dolor. Lo útil es bloquear **todo Tor** donde no hay razón de negocio para recibirlo: en la consola de
  AWS con una política IAM con `aws:SourceIp` o SSO con acceso condicional, en la API de producción con WAF y
  `AWSManagedRulesAnonymousIpList`, y en la salida de las VPC restringiendo el egress.
- **Lo que más vale es el comportamiento, no la IP.** Un usuario de servicio con contraseña de consola, `AdministratorAccess`
  adjuntada a un usuario y descargas masivas de S3. Eso es lo que detectan las reglas Sigma de la parte B.

## Cómo repetir la consulta

```powershell
$ip = "185.220.101.22"
```
```powershell
Invoke-RestMethod "https://stat.ripe.net/data/prefix-overview/data.json?resource=$ip" | Select-Object -ExpandProperty data | Select-Object resource, asns
```
```powershell
Invoke-RestMethod "https://internetdb.shodan.io/$ip"
```
```powershell
Invoke-RestMethod "https://api.greynoise.io/v3/community/$ip"
```
```powershell
(Invoke-RestMethod "https://otx.alienvault.com/api/v1/indicators/IPv4/$ip/general").pulse_info.count
```
```powershell
$lista = [Text.Encoding]::UTF8.GetString((Invoke-WebRequest -UseBasicParsing "https://check.torproject.org/torbulkexitlist").Content) -split "`r?`n"; $lista -contains $ip
```

La última línea convierte la respuesta a texto antes de buscar la IP. Sin esa conversión, PowerShell 5.1 devuelve bytes y la
búsqueda da `False` aunque la IP esté en la lista. Eso fue justo lo que pasó, y está contado en el reporte de IA del
[README](../README.md).
