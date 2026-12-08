# Pipeline de seguridad

Hay tres workflows en `.github/workflows/`. Corren en paralelo en cada push o PR a `main`.

| Workflow | Qué hace | Cuándo bloquea |
|---|---|---|
| `sast-sca.yml` (A) | Semgrep sobre `src/` con las reglas propias y `p/javascript`, `p/nodejs` y `p/secrets`. Trivy fs para SCA y el SBOM en CycloneDX | Un hallazgo ERROR o WARNING sin supresión documentada. Un CVSSv3 de 8.0 o más en una dependencia directa, o de 9.0 o más en una indirecta |
| `dast-zap.yml` (B) | Levanta la app de `src/` con un secreto temporal, genera un JWT HS256 y pasa ZAP con `Authorization: Bearer` contra `/health` y `/api/items` | Cobertura del OpenAPI por debajo del 80 % o alguna alerta HIGH/CRITICAL. Cada alerta MEDIUM abre un issue `security/medium`, sin repetir los que ya están abiertos |
| `container-iac-secrets.yml` (C) | Gitleaks sobre todo el repo y su historial, Checkov, revisión del tag de la imagen base, build y Trivy sobre la imagen | Un secreto, `0.0.0.0/0` en los puertos 22 o 3389, una imagen base sin tag o con `:latest`, o un CRITICAL en la imagen |

El job `gate` del workflow C es el check que hay que marcar como requerido en `main`.

## Alcance

El pipeline cubre la aplicación de `src/`, junto con el Dockerfile, `infra/` y las dependencias de la raíz. `vapt-lab/` es el laboratorio del entregable VAPT y queda **fuera** de SAST, SCA, DAST, SBOM y de la imagen. Gitleaks sí revisa todo el repositorio, porque un secreto filtrado es un problema esté donde esté.

## Supresiones (SAST)

Van en `security/suppressions.json`. Cada entrada lleva **id** (la regla), **reason**, **date** (`YYYY-MM-DD`) y **owner**, y puede llevar **path**. Si falta un campo o la fecha no es válida, la supresión no cuenta y el hallazgo sigue bloqueando. Por ahora no hay ninguna.

## Reglas propias de Semgrep (`.semgrep/custom-rules.yml`)

1. `custom-express-jwt-no-algorithms` (CWE-347). Toda llamada a `jwt.verify()` tiene que fijar `algorithms`, como hace `src/index.js`.
2. `custom-express-hardcoded-secret-fallback` (CWE-798). Prohíbe usar un literal no vacío como respaldo de `process.env`.

## Hook pre-commit (Gitleaks)

El hook está en `.githooks/pre-commit`. Cada persona lo activa una vez con:

```
git config core.hooksPath .githooks
```

Necesita `gitleaks` instalado. En CI el mismo control corre en el workflow C.

## Break-glass

1. Se lanza el workflow C a mano con `break_glass=true` y una `justification` con el ticket o incidente.
2. Si Trivy encuentra un CRITICAL, el workflow abre un issue con la etiqueta `CRITICAL`.
3. El job `break-glass` espera a que lo apruebe uno de los revisores del **environment `break-glass`**. GitHub no deja pedir
   más de una aprobación en un environment, así que este paso es el primer filtro, no el de los dos aprobadores.
4. Una vez aprobado, agrega una fila a `security/break-glass-log.md` y abre un PR. Como `security/` está en CODEOWNERS y la
   protección de rama pide dos aprobaciones, ese PR es el que exige a los dos aprobadores, y el registro queda en el historial.
5. El job `gate` solo deja pasar el CRITICAL si el break-glass se aprobó y quedó registrado.

### Lo que hay que configurar en GitHub

Esto no vive en el repositorio. Lo aplica alguien con permisos de administrador. En el plan gratis de GitHub, los revisores de
un environment y la protección de rama solo están disponibles si el repositorio es público.

```
gh api -X PUT repos/Mateo454/PruebaFinanzautos/branches/main/protection --input - <<'JSON'
{
  "required_status_checks": { "strict": true, "contexts": ["Gate de seguridad (check requerido)"] },
  "enforce_admins": true,
  "required_pull_request_reviews": { "required_approving_review_count": 2, "require_code_owner_reviews": true, "dismiss_stale_reviews": true },
  "restrictions": null
}
JSON
```

- Crear el environment `break-glass` en Settings → Environments, con los revisores de seguridad en *Required reviewers* y
  *Prevent self-review*. Basta con que uno apruebe; las dos aprobaciones las pide el PR del registro.
- En Settings → Actions → General, permitir que Actions cree pull requests.
- Con solo dos propietarios, y uno de ellos como autor, un PR propio nunca junta dos aprobaciones. Hace falta un tercer revisor o un equipo en `CODEOWNERS`.

## Tiempo del pipeline (objetivo: 15 minutos o menos)

Cada job tiene su `timeout-minutes`. En A son 10 y 10. En B son 15. En C son 15 para el escaneo, 5 para break-glass y 2 para el gate. Lo que mantiene el tiempo bajo:

- Los workflows A, B y C corren a la vez, igual que los dos jobs de A. El total es lo que tarde el job más lento.
- Hay caché de npm (`setup-node`), del binario y la base de datos de Trivy (`actions/cache`) y de las capas de Docker (`type=gha`, sin `--no-cache`).
- Semgrep, Trivy, Gitleaks y ZAP tienen versión fija. Las corridas son reproducibles y no hay que resolver «latest» cada vez.
- En los PR, Semgrep usa `--baseline-commit` y solo reporta lo nuevo.
- El alcance está acotado. Trivy salta `node_modules`, y ZAP tiene `maxScanDurationInMins: 5` y un spider de 2 minutos.

Duraciones medidas en GitHub Actions el 8 de diciembre de 2026, sobre las ejecuciones por push a `main`, una por commit:

| Workflow | Ejecuciones | Promedio | Mínima | Máxima |
|---|---|---|---|---|
| A · SAST + SCA + SBOM | 20 | 29 s | 22 s | 38 s |
| B · DAST autenticado | 19 | 75 s | 68 s | 92 s |
| C · Container + IaC + Secrets | 18 | 81 s | 65 s | 102 s |

Como los tres corren en paralelo, el pipeline completo tarda lo que el más lento: menos de 2 minutos, muy por debajo del
límite de 15.

## Probar los gates en local

Los scripts de `.github/scripts/` son Node puro, sin dependencias. Se pueden correr contra un informe de ejemplo:

```
node .github/scripts/check-semgrep.js semgrep-report.json security/suppressions.json
node .github/scripts/check-sca.js trivy-sca.json
node .github/scripts/check-dockerfile.js Dockerfile
node .github/scripts/openapi-coverage.js openapi.json staging.log 80
```
