"use strict";
// Lee el JSON de `trivy fs`. Una dependencia directa bloquea desde CVSS v3 8.0 y una indirecta desde 9.0.
// Tomamos como directa la que aparece en dependencies o devDependencies del package.json vecino al lockfile.

const fs = require("node:fs");
const path = require("node:path");

const reportPath = process.argv[2] || "trivy-sca.json";
const DIRECT_LIMIT = 8.0;
const INDIRECT_LIMIT = 9.0;

function directDeps(lockTarget) {
  const pkgFile = path.join(path.dirname(lockTarget), "package.json");
  if (!fs.existsSync(pkgFile)) return new Set();
  const pkg = JSON.parse(fs.readFileSync(pkgFile, "utf8"));
  return new Set([...Object.keys(pkg.dependencies ?? {}), ...Object.keys(pkg.devDependencies ?? {})]);
}

function maxV3(vuln) {
  const scores = Object.values(vuln.CVSS ?? {})
    .map((m) => m?.V3Score)
    .filter((n) => typeof n === "number");
  return scores.length ? Math.max(...scores) : 0;
}

const report = JSON.parse(fs.readFileSync(reportPath, "utf8"));
const violations = [];
for (const res of report.Results ?? []) {
  const direct = directDeps(res.Target);
  for (const v of res.Vulnerabilities ?? []) {
    const isDirect = direct.has(v.PkgName);
    const score = maxV3(v);
    if (score >= (isDirect ? DIRECT_LIMIT : INDIRECT_LIMIT)) {
      violations.push(`[${isDirect ? "DIRECTA" : "INDIRECTA"}] ${v.PkgName}@${v.InstalledVersion} ${v.VulnerabilityID} CVSSv3=${score} (${res.Target})`);
    }
  }
}

if (violations.length > 0) {
  console.error("SCA BLOQUEADO:\n" + violations.map((x) => `  - ${x}`).join("\n"));
  process.exit(1);
}
console.log("SCA APROBADO");
