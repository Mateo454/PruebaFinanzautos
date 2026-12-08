"use strict";

const crypto = require("node:crypto");
const fs = require("node:fs");
const net = require("node:net");
const path = require("node:path");

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.name = "HttpError";
    this.status = status;
  }
}

// V10: compara secretos en tiempo constante para no filtrar nada por temporización.
// Al hashear primero, las dos entradas quedan del mismo largo y timingSafeEqual no falla.
function safeEqual(a, b) {
  const ha = crypto.createHash("sha256").update(String(a)).digest();
  const hb = crypto.createHash("sha256").update(String(b)).digest();
  return crypto.timingSafeEqual(ha, hb);
}

// V03: la URL tiene que ser https, sin usuario ni clave, en el puerto 443 y con un host de la lista.
// IPs literales y nombres locales quedan fuera aunque alguien los meta en la lista por error.
function assertAllowedUrl(raw, allowedHosts) {
  if (typeof raw !== "string" || raw.length === 0 || raw.length > 2048) {
    throw new HttpError(400, "parametro url invalido");
  }
  let url;
  try {
    url = new URL(raw);
  } catch {
    throw new HttpError(400, "url invalida");
  }
  if (url.protocol !== "https:") throw new HttpError(403, "solo se permite https");
  if (url.username || url.password) throw new HttpError(403, "credenciales en la url no permitidas");
  if (url.port && url.port !== "443") throw new HttpError(403, "puerto no permitido");

  const host = url.hostname.toLowerCase();
  const bare = host.replace(/^\[|\]$/g, "");
  const isLocalName = host === "localhost" || /\.(localhost|local|internal)$/.test(host);
  if (net.isIP(bare) !== 0 || isLocalName || !allowedHosts.includes(host)) {
    throw new HttpError(403, "host no permitido");
  }
  return url;
}

// V06: solo aceptamos nombres simples, sin separadores, sin ".." y sin nombres reservados de
// Windows. Además, la ruta resuelta tiene que quedar dentro de baseDir.
const SAFE_FILE_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/;
const WINDOWS_RESERVED = /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$/i;

function resolveInside(baseDir, fileName) {
  if (typeof fileName !== "string" || fileName.length === 0) {
    throw new HttpError(400, "parametro file invalido");
  }
  if (!SAFE_FILE_NAME.test(fileName) || WINDOWS_RESERVED.test(fileName)) {
    throw new HttpError(403, "ruta no permitida");
  }
  const base = path.resolve(baseDir);
  const target = path.resolve(base, fileName);
  if (!target.startsWith(base + path.sep)) throw new HttpError(403, "ruta no permitida");
  return target;
}

function readConfinedFile(baseDir, fileName) {
  const target = resolveInside(baseDir, fileName);
  let real;
  try {
    real = fs.realpathSync(target);
  } catch {
    throw new HttpError(404, "no encontrado");
  }
  const realBase = fs.realpathSync(path.resolve(baseDir));
  // Un enlace simbólico dentro de files/ podría apuntar afuera, por eso se compara la ruta real.
  if (!real.startsWith(realBase + path.sep)) throw new HttpError(403, "ruta no permitida");
  if (!fs.statSync(real).isFile()) throw new HttpError(404, "no encontrado");
  return fs.readFileSync(real, "utf8");
}

module.exports = { HttpError, safeEqual, assertAllowedUrl, resolveInside, readConfinedFile };
