# 0002. Semgrep y Trivy en vez de SonarQube y Dependency-Check

- **Estado:** aceptada
- **Fecha:** 2026-12-05

## Contexto

El punto 01-A permite elegir entre Semgrep o SonarQube para SAST, y entre Trivy o OWASP Dependency-Check para SCA. El pipeline
completo tiene que terminar en 15 minutos o menos.

## Decisión

- **SAST con Semgrep**, con reglas propias en `.semgrep/custom-rules.yml` y las supresiones en `security/suppressions.json`,
  cada una con razón, fecha y responsable.
- **SCA con Trivy fs**, que además genera el SBOM en CycloneDX. Trivy también escanea la imagen en el workflow C, así que una
  sola herramienta cubre dependencias e imagen.

## Consecuencias

- No hace falta un servidor de SonarQube ni una base de datos de NVD descargada en cada ejecución, que es lo que vuelve lento a
  Dependency-Check. Cada workflow tarda alrededor de 2 minutos.
- Las reglas propias de Semgrep se escriben en YAML y se validan con `semgrep --validate` en el mismo pipeline.
- El gate de supresiones lo hace un script propio (`.github/scripts/check-semgrep.js`), porque Semgrep no exige por sí solo
  la razón, la fecha y el responsable.
- Las versiones de Semgrep y Trivy están fijadas en los workflows. Actualizarlas es una tarea manual.
