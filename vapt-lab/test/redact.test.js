"use strict";

// V08: pruebas de redactPii y del logger en todos los niveles.

const { describe, test } = require("node:test");
const assert = require("node:assert/strict");

const { redactPii, redactText, createLogger, logSafe, LEVELS } = require("../lib/redact");

describe("redactPii", () => {
  test("redacta por nombre de clave y conserva el resto", () => {
    const out = redactPii({ email: "ana@correo.com", doc: "1001", msg: "ayuda", user: "ana" });
    assert.deepEqual(out, { email: "[REDACTED_EMAIL]", doc: "[REDACTED_ID]", msg: "ayuda", user: "ana" });
  });
  test("claves en distintos formatos y objetos anidados / arreglos", () => {
    const out = redactPii({ "X-Api-Key": "k", Authorization: "Bearer zzz", list: [{ Telefono: "3001234567" }], deep: { Cedula: 123 } });
    assert.equal(out["X-Api-Key"], "[REDACTED_SECRET]");
    assert.equal(out.Authorization, "[REDACTED_SECRET]");
    assert.equal(out.list[0].Telefono, "[REDACTED_PHONE]");
    assert.equal(out.deep.Cedula, "[REDACTED_ID]");
  });
  test("texto libre: correos, cedulas, celulares, tarjetas, JWT y claves", () => {
    const text = "juan@x.com cedula 1.234.567.890 cel +57 300 123 4567 tarjeta 4111 1111 1111 1111 password=abc123 eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.firma";
    const out = redactText(text);
    for (const leak of ["juan@x.com", "1.234.567.890", "300 123 4567", "4111", "abc123", "eyJhbGci"]) {
      assert.ok(!out.includes(leak), `se filtro ${leak}: ${out}`);
    }
  });
  test("texto sin PII queda intacto y la redaccion es idempotente", () => {
    assert.equal(redactText("plan-basico ayuda"), "plan-basico ayuda");
    const once = redactPii({ email: "a@b.co", msg: "hola 3001234567" });
    assert.deepEqual(redactPii(once), once);
  });
  test("referencias circulares y errores no rompen ni filtran", () => {
    const a = { email: "a@b.co" };
    a.self = a;
    assert.equal(redactPii(a).self, "[Circular]");
    const err = redactPii(new Error("fallo con ana@correo.com"));
    assert.doesNotMatch(JSON.stringify(err), /ana@correo\.com/);
  });
});

describe("logger: todos los niveles pasan por el sanitizador", () => {
  const payload = { email: "ana@correo.com", doc: "1001", note: "contacto ana@correo.com cedula 1234567890" };

  test("debug / info / warn / error (y log) redactan PII", () => {
    assert.deepEqual(LEVELS, ["debug", "info", "warn", "error"]);
    const seen = [];
    const logger = createLogger((level, line) => seen.push({ level, line }));
    for (const level of LEVELS) logger[level]("evento", payload, new Error("x ana@correo.com"));
    logger.log("alias de info", payload);
    assert.equal(seen.length, 5);
    assert.deepEqual(seen.map((s) => s.level), ["debug", "info", "warn", "error", "info"]);
    for (const { level, line } of seen) {
      assert.doesNotMatch(line, /ana@correo\.com|1001|1234567890/, `nivel ${level} filtro PII: ${line}`);
      assert.match(line, /\[REDACTED_EMAIL\]/);
    }
  });
  test("logSafe escribe en console.<nivel> ya redactado", () => {
    const original = {};
    const captured = [];
    for (const level of LEVELS) {
      original[level] = console[level];
      console[level] = (line) => captured.push({ level, line });
    }
    try {
      for (const level of LEVELS) logSafe(level, "SUPPORT:", payload);
    } finally {
      for (const level of LEVELS) console[level] = original[level];
    }
    assert.deepEqual(captured.map((c) => c.level), LEVELS);
    for (const { line } of captured) assert.doesNotMatch(line, /ana@correo\.com|1001/);
  });
  test("nivel invalido => error", () => {
    assert.throws(() => logSafe("trace", "x"), /nivel de log invalido/);
  });
});
