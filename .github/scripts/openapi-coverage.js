"use strict";
// Cuenta qué operaciones del OpenAPI (método y ruta) llegaron al servidor durante el escaneo de ZAP,
// según el log de acceso del staging. Falla si el porcentaje queda por debajo del umbral, 80 por defecto.
// Uso: node openapi-coverage.js <openapi.json> <staging.log> [umbral]

const fs = require("node:fs");

const [specFile, logFile, minArg] = process.argv.slice(2);
const min = Number(minArg ?? 80);
const spec = JSON.parse(fs.readFileSync(specFile, "utf8"));
const seen = fs.existsSync(logFile)
  ? [...fs.readFileSync(logFile, "utf8").matchAll(/^ACCESS (\w+) (\S+) \d+$/gm)].map((m) => ({ method: m[1], url: m[2] }))
  : [];

const METHODS = ["get", "post", "put", "patch", "delete", "head", "options"];
const escapeRe = (s) => s.replace(/[.*+?^$()|[\]\\]/g, "\\$&");

const ops = [];
for (const [route, item] of Object.entries(spec.paths ?? {})) {
  for (const method of Object.keys(item).filter((k) => METHODS.includes(k))) {
    const pattern = route.split(/(\{[^}]+\})/).map((part) => (part.startsWith("{") ? "[^/]+" : escapeRe(part))).join("");
    ops.push({ id: `${method.toUpperCase()} ${route}`, method: method.toUpperCase(), re: new RegExp(`^${pattern}/?$`) });
  }
}

const covered = ops.filter((op) => seen.some((s) => s.method === op.method && op.re.test(s.url)));
const missing = ops.filter((op) => !covered.includes(op)).map((op) => op.id);
const pct = ops.length === 0 ? 100 : Math.round((covered.length / ops.length) * 100);

const line = `Cobertura OpenAPI: ${pct}% (${covered.length}/${ops.length})` + (missing.length ? ` · sin cubrir: ${missing.join(", ")}` : "");
console.log(line);
if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, `### DAST\n- ${line}\n`);
if (pct < min) {
  console.error(`DAST BLOQUEADO: cobertura ${pct}% < ${min}%`);
  process.exit(1);
}
