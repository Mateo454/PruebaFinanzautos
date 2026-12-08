# 0001. Node.js con Express para la aplicación y el laboratorio

- **Estado:** aceptada
- **Fecha:** 2026-12-05

## Contexto

La prueba deja libre el stack de la aplicación mínima (entregable 01) y del laboratorio VAPT (entregable 02). Necesitaba algo
que arrancara rápido en GitHub Actions, que tuviera buen soporte en Semgrep, Trivy y ZAP, y en lo que pudiera escribir las
remediaciones y sus pruebas sin dependencias pesadas.

## Decisión

Node.js 22 con Express en los dos casos. La aplicación de `src/` usa `jsonwebtoken` para el JWT del DAST. El laboratorio solo
depende de Express y sus pruebas usan `node:test`, que viene con Node.

## Consecuencias

- La imagen parte de `node:22.12.0-alpine3.21` fijada por digest, que es pequeña y fácil de escanear con Trivy.
- Las dos reglas propias de Semgrep son específicas de Express y `jsonwebtoken`, así que tienen sentido para este stack.
- El laboratorio corre sus 49 pruebas sin instalar un framework de pruebas.
- Las vulnerabilidades que dependen de otro stack, como la deserialización de Java, quedan fuera del laboratorio.
