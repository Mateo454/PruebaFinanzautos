# 0003. Break-glass en dos pasos: environment de GitHub y PR con dos aprobaciones

- **Estado:** aceptada
- **Fecha:** 2026-12-06

## Contexto

El punto 01-D pide un break-glass con dos aprobadores por CODEOWNERS, un issue CRITICAL automático y un registro auditado en el
historial del repositorio. Un environment de GitHub puede tener varios revisores, pero el job avanza con la aprobación de uno
solo de ellos. No hay forma de exigir dos.

## Decisión

El break-glass tiene dos pasos:

1. **Environment `break-glass`.** El job espera a que lo apruebe uno de los revisores, con *Prevent self-review* activado.
2. **PR al registro.** Después de la aprobación, el workflow agrega una fila a `security/break-glass-log.md` y abre un PR. Como
   `security/` está en `CODEOWNERS` y la protección de `main` pide dos aprobaciones, ese PR es el que exige a los dos aprobadores.

El job `gate` solo deja pasar un CRITICAL si el break-glass se aprobó y quedó registrado. El issue CRITICAL se abre aparte, en
cuanto Trivy encuentra el hallazgo.

## Consecuencias

- El registro queda en el historial de git, con quién aprobó y por qué.
- Hacen falta al menos tres personas con acceso, o un equipo en `CODEOWNERS`. Con dos revisores y uno de ellos como autor del PR,
  nunca se juntan dos aprobaciones.
- En el plan gratis de GitHub, los revisores del environment y la protección de rama solo funcionan si el repositorio es público.
