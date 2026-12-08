# 0006. Threat Intel Set como Terraform aparte del baseline

- **Estado:** aceptada
- **Fecha:** 2026-12-07

## Contexto

El punto 04-A pide crear un Threat Intel Set de GuardDuty con las IPs del incidente y documentar su carga por AWS CLI o
Terraform. El baseline del punto 03 ya tiene un módulo de monitoreo donde ese recurso encajaría.

## Decisión

Escribirlo como un Terraform independiente en `incident-response/A-iocs/terraform/`, con estado local, que lee directamente
`threat-intel-set.txt`.

- El nombre del objeto en S3 lleva el hash del contenido. Cuando la lista cambia, cambia la ruta y GuardDuty la vuelve a leer en
  el mismo `apply`, sin reactivar el set a mano.
- El `plan` falla si la lista está vacía, si una línea no es una IP o un CIDR, o si hay una IP privada como `10.0.2.45`.
- Usa el detector de GuardDuty que ya existe, en vez de crear otro.

## Consecuencias

- El entregable 03 no cambia por el incidente, y cada entregable se puede revisar por separado.
- En la operación normal, este recurso debería pasar al módulo `monitoring`, con una lista por entorno y un backend S3.
- La lista se mantiene en un solo archivo, que también sirve para la carga por AWS CLI.
