"use strict";

// V02 (JWT) y V04 (XXE). Lo malicioso se rechaza y el uso normal sigue funcionando.

const { describe, test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");

const { createApp } = require("../app");
const { createLogger } = require("../lib/redact");
const jwt = require("../lib/jwt");

const silent = createLogger(() => {});
const SECRET = crypto.randomBytes(32).toString("hex");
const PASSWORD = crypto.randomBytes(12).toString("hex");
let clockMs = 1_700_000_000_000;

function setup() {
  const ctx = {};
  before(
    () =>
      new Promise((resolve) => {
        const app = createApp({ logger: silent, adminApiKey: "k".repeat(16), adminPassword: PASSWORD, jwtSecret: SECRET, now: () => clockMs });
        ctx.server = app.listen(0, "127.0.0.1", () => {
          ctx.base = `http://127.0.0.1:${ctx.server.address().port}`;
          resolve();
        });
      })
  );
  after(() => new Promise((resolve) => ctx.server.close(resolve)));
  return ctx;
}

const b64u = (o) => Buffer.from(typeof o === "string" ? o : JSON.stringify(o)).toString("base64url");
const me = (ctx, token) => fetch(`${ctx.base}/me`, { headers: token ? { authorization: `Bearer ${token}` } : {} });

describe("V02 JWT (/login + /me)", () => {
  const ctx = setup();
  const claims = () => ({ sub: "2", role: "admin", iss: "vapt-lab", aud: "vapt-lab-api", exp: Math.floor(clockMs / 1000) + 600 });

  test("token alg:none => 401", async () => {
    const forged = `${b64u({ alg: "none", typ: "JWT" })}.${b64u(claims())}.`;
    assert.equal((await me(ctx, forged)).status, 401);
    const forged2 = `${b64u({ alg: "none", typ: "JWT" })}.${b64u(claims())}.${b64u("x")}`;
    assert.equal((await me(ctx, forged2)).status, 401);
  });
  test("firma incorrecta, otro algoritmo, payload alterado y expirado => 401", async () => {
    const good = jwt.sign({ sub: "1", role: "user" }, SECRET, { now: () => clockMs });
    const [h, , s] = good.split(".");
    assert.equal((await me(ctx, `${h}.${b64u({ ...claims(), sub: "2" })}.${s}`)).status, 401, "payload alterado");
    const other = jwt.sign({ sub: "2", role: "admin" }, "x".repeat(40), { now: () => clockMs });
    assert.equal((await me(ctx, other)).status, 401, "otro secreto");
    const hs512 = `${b64u({ alg: "HS512", typ: "JWT" })}.${b64u(claims())}.${crypto.createHmac("sha512", SECRET).update("a").digest("base64url")}`;
    assert.equal((await me(ctx, hs512)).status, 401, "HS512");
    const old = jwt.sign({ sub: "2" }, SECRET, { now: () => clockMs - 3_600_000 });
    assert.equal((await me(ctx, old)).status, 401, "expirado");
    const wrongIss = jwt.sign({ sub: "2" }, SECRET, { now: () => clockMs, issuer: "otro" });
    assert.equal((await me(ctx, wrongIss)).status, 401, "iss incorrecto");
  });
  test("sin token o basura => 401", async () => {
    assert.equal((await me(ctx)).status, 401);
    assert.equal((await me(ctx, "abc")).status, 401);
  });
  test("flujo legitimo: login => JWT HS256 con exp => /me 200", async () => {
    const login = await fetch(`${ctx.base}/login`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ user: "admin", password: PASSWORD })
    });
    assert.equal(login.status, 200);
    const { token } = await login.json();
    const header = JSON.parse(Buffer.from(token.split(".")[0], "base64url").toString());
    assert.equal(header.alg, "HS256");
    const r = await me(ctx, token);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), { id: 2, user: "admin", role: "admin" });
    clockMs += 16 * 60_000; // pasados 15 min el mismo token ya no sirve
    assert.equal((await me(ctx, token)).status, 401);
  });
  test("secreto corto no puede firmar", () => {
    assert.throws(() => jwt.sign({ sub: "1" }, "corto"), /secreto/);
  });
});

describe("V04 XXE (/xml)", () => {
  const ctx = setup();
  const post = (body) =>
    fetch(`${ctx.base}/xml`, { method: "POST", headers: { "content-type": "application/xml" }, body });

  test("DOCTYPE/ENTITY SYSTEM (file://, http://) => 400 sin contenido", async () => {
    const payloads = [
      '<?xml version="1.0"?><!DOCTYPE r [<!ENTITY x SYSTEM "file:///etc/passwd">]><r>&x;</r>',
      '<!DOCTYPE r [<!ENTITY x SYSTEM "http://169.254.169.254/latest/meta-data/">]><r>&x;</r>',
      '<!DOCTYPE r [<!ENTITY a "aaaa"><!ENTITY b "&a;&a;&a;&a;">]><r>&b;</r>',
      '<!doctype r SYSTEM "http://evil/x.dtd"><r/>',
      "<r>&desconocida;</r>",
      '<?xml-stylesheet href="http://evil/x.xsl"?><r/>'
    ];
    for (const p of payloads) {
      const r = await post(p);
      assert.equal(r.status, 400, p);
      assert.doesNotMatch(await r.text(), /root:|passwd|169\.254/);
    }
  });
  test("XML mal formado o demasiado grande => rechazo", async () => {
    assert.equal((await post("<a><b></a>")).status, 400);
    assert.equal((await post("<a/><b/>")).status, 400);
    assert.equal((await post("")).status, 400);
    assert.ok([400, 413].includes((await post(`<a>${"x".repeat(40_000)}</a>`)).status));
  });
  test("flujo legitimo => 200 con el XML", async () => {
    const r = await post('<?xml version="1.0"?><pedido id="7"><item>plan-basico</item><nota>a &amp; b &lt; c</nota></pedido>');
    assert.equal(r.status, 200);
    const body = await r.json();
    assert.match(body.parsed, /^<pedido id="7">.*<\/pedido>$/);
  });
});
