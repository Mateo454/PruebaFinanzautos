"use strict";
// Los hallazgos ERROR y WARNING de Semgrep bloquean, salvo que tengan una supresión en
// security/suppressions.json con id, reason, date (YYYY-MM-DD) y owner. Si a la supresión le
// falta un campo o la fecha no es válida, no cuenta y el hallazgo sigue bloqueando.

const fs = require("node:fs");

const reportPath = process.argv[2] || "semgrep-report.json";
const suppPath = process.argv[3] || "security/suppressions.json";
const BLOCKING = new Set(["ERROR", "WARNING"]);
const isText = (v) => typeof v === "string" && v.trim() !== "";
const isDate = (v) => /^\d{4}-\d{2}-\d{2}$/.test(v) && !Number.isNaN(Date.parse(v));

function loadSuppressions(file) {
  if (!fs.existsSync(file)) return { valid: [], rejected: [] };
  const all = JSON.parse(fs.readFileSync(file, "utf8")).suppressions ?? [];
  const valid = [];
  const rejected = [];
  for (const s of all) {
    const ok = ["id", "reason", "date", "owner"].every((k) => isText(s[k])) && isDate(s.date);
    (ok ? valid : rejected).push(s);
  }
  return { valid, rejected };
}

const report = JSON.parse(fs.readFileSync(reportPath, "utf8"));
const { valid, rejected } = loadSuppressions(suppPath);
const blocking = [];
const applied = [];

for (const r of report.results ?? []) {
  const sev = String(r.extra?.severity ?? "").toUpperCase();
  if (!BLOCKING.has(sev)) continue;
  const label = `${r.check_id} [${sev}] en ${r.path}:${r.start?.line ?? 0}`;
  const hit = valid.find((s) => s.id === r.check_id && (!s.path || s.path === r.path));
  if (hit) applied.push(`${label} (suprimido por ${hit.owner}, ${hit.date}: ${hit.reason})`);
  else blocking.push(label);
}

const summary = [
  "### SAST (Semgrep)",
  `- Supresiones válidas: ${valid.length} · rechazadas por formato: ${rejected.length}`,
  `- Hallazgos suprimidos: ${applied.length}`,
  ...applied.map((a) => `  - ${a}`),
  `- Hallazgos bloqueantes: ${blocking.length}`,
  ...blocking.map((b) => `  - ${b}`),
  "",
].join("\n");
if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, summary);
console.log(summary);

if (blocking.length > 0) {
  console.error("GATE SAST BLOQUEADO");
  process.exit(1);
}
console.log("GATE SAST APROBADO");
