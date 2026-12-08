# 0005. Laboratorio VAPT propio en lugar de una aplicación de terceros

- **Estado:** aceptada
- **Fecha:** 2026-12-06

## Contexto

El punto 02 permite usar OWASP Juice Shop, WebGoat o DVWA, o construir una aplicación propia. Para cada vulnerabilidad hay que
mostrar la PoC, corregir el código y probar que el ataque se rechaza y que el uso normal sigue funcionando.

## Decisión

Construir `vapt-lab/`, una aplicación Express mínima con un endpoint por cada tipo de vulnerabilidad (V01 a V10). Primero se
versionó la versión vulnerable (commit `feat(02)`), después las correcciones (`fix(02)`) y por último las pruebas (`test(02)`).

## Consecuencias

- La remediación es código propio, no un parche documentado sobre una aplicación ajena, y cada corrección tiene su par de
  pruebas en `vapt-lab/test/`.
- El historial muestra el antes y el después de cada vulnerabilidad, incluida la clave quemada de V10.
- V02 no tenía comportamiento vulnerable que demostrar, porque el laboratorio original no validaba tokens. Se agregó con la
  defensa aplicada y el informe lo explica.
- El laboratorio queda fuera del pipeline de SAST, SCA y DAST, para que sus vulnerabilidades a propósito no bloqueen la
  aplicación real. Gitleaks sí lo revisa.
