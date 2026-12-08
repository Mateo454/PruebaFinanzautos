"use strict";

// V02: JWT HS256 mínimo y sin dependencias. verify() no se fía del header del token. Solo
// acepta HS256, así que "none", HS384 o RS256 no pasan, y exige firma válida, exp, iss y aud.

const crypto = require("node:crypto");

const ALG = "HS256";
const b64u = (buf) => Buffer.from(buf).toString("base64url");
const B64U_RE = /^[A-Za-z0-9_-]+$/;

class JwtError extends Error {}

function hmac(secret, data) {
  return crypto.createHmac("sha256", secret).update(data).digest();
}

function sign(payload, secret, { expiresInSeconds = 900, issuer = "vapt-lab", audience = "vapt-lab-api", now = Date.now } = {}) {
  if (typeof secret !== "string" || secret.length < 32) throw new JwtError("secreto JWT demasiado corto (min 32)");
  const iat = Math.floor(now() / 1000);
  const claims = { ...payload, iss: issuer, aud: audience, iat, exp: iat + expiresInSeconds };
  const head = b64u(JSON.stringify({ alg: ALG, typ: "JWT" }));
  const body = b64u(JSON.stringify(claims));
  return `${head}.${body}.${b64u(hmac(secret, `${head}.${body}`))}`;
}

function verify(token, secret, { algorithms = [ALG], issuer = "vapt-lab", audience = "vapt-lab-api", now = Date.now } = {}) {
  if (!Array.isArray(algorithms) || algorithms.length === 0 || algorithms.some((a) => a !== ALG)) {
    throw new JwtError("algoritmos no soportados");
  }
  if (typeof token !== "string" || token.length > 2048) throw new JwtError("token invalido");
  const parts = token.split(".");
  if (parts.length !== 3 || !parts.every((p) => B64U_RE.test(p))) throw new JwtError("token invalido");
  const [head, body, sig] = parts;
  let header;
  let claims;
  try {
    header = JSON.parse(Buffer.from(head, "base64url").toString("utf8"));
    claims = JSON.parse(Buffer.from(body, "base64url").toString("utf8"));
  } catch {
    throw new JwtError("token invalido");
  }
  // Con la lista cerrada de algoritmos no cabe alg:none ni la confusión de algoritmos.
  if (!header || !algorithms.includes(header.alg)) throw new JwtError("algoritmo no permitido");
  const expected = hmac(secret, `${head}.${body}`);
  const given = Buffer.from(sig, "base64url");
  if (given.length !== expected.length || !crypto.timingSafeEqual(given, expected)) throw new JwtError("firma invalida");
  const nowSec = Math.floor(now() / 1000);
  if (!claims || typeof claims.exp !== "number" || claims.exp <= nowSec) throw new JwtError("token expirado");
  if (claims.iss !== issuer || claims.aud !== audience) throw new JwtError("emisor o audiencia invalidos");
  return claims;
}

module.exports = { sign, verify, JwtError };
