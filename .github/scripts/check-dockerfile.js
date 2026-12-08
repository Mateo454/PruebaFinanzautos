"use strict";
// Cada FROM tiene que llevar un tag explícito que no sea latest. Mejor si además trae digest.

const fs = require("node:fs");

const file = process.argv[2] || "Dockerfile";
const stages = new Set();
const bad = [];
const images = [];

const FROM_RE = /^\s*FROM\s+(?:--platform=\S+\s+)?(\S+)(?:\s+AS\s+(\S+))?/gim;
for (const m of fs.readFileSync(file, "utf8").matchAll(FROM_RE)) {
  const image = m[1];
  const alias = m[2];
  if (alias) stages.add(alias);
  if (stages.has(image)) continue; // parte de una etapa anterior del mismo Dockerfile
  images.push(image);
  const ref = image.split("@")[0];
  const tag = ref.includes(":") ? ref.split(":").pop() : "";
  const hasDigest = image.includes("@sha256:");
  if (image !== "scratch" && (tag === "latest" || (!tag && !hasDigest))) bad.push(image);
}

if (images.length === 0) {
  console.error("No se encontró ninguna instrucción FROM");
  process.exit(1);
}
if (bad.length > 0) {
  console.error(`CONTENEDOR BLOQUEADO: imagen base sin tag pinneado o con :latest -> ${bad.join(", ")}`);
  process.exit(1);
}
console.log(`TAG PINNEADO VALIDADO: ${images.join(", ")}`);
