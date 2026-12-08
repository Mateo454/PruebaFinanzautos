"use strict";

// Cada corrección tiene dos pruebas: el payload malicioso se rechaza y el uso normal sigue funcionando.

const { describe, test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const { createApp } = require("../app");
const { createLogger } = require("../lib/redact");
const { createRateLimiter } = require("../lib/rate-limit");

const silent = createLogger(() => {});
const API_KEY = crypto.randomBytes(16).toString("hex");
const ADMIN_PASSWORD = crypto.randomBytes(12).toString("hex");

function startServer(options = {}) {
  const app = createApp({ logger: silent, adminApiKey: API_KEY, adminPassword: ADMIN_PASSWORD, ...options });
  return new Promise((resolve) => {
    const server = app.listen(0, "127.0.0.1", () => {
      resolve({ server, base: `http://127.0.0.1:${server.address().port}` });
    });
  });
}

function setup(options) {
  const ctx = {};
  before(async () => Object.assign(ctx, await startServer(options)));
  after(() => new Promise((resolve) => ctx.server.close(resolve)));
  return ctx;
}

const getJson = async (url, init) => {
  const res = await fetch(url, init);
  const text = await res.text();
  let body;
  try { body = JSON.parse(text); } catch { body = text; }
  return { status: res.status, headers: res.headers, body, text };
};
const postJson = (url, data) =>
  getJson(url, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(data) });

describe("V01 SQL Injection (/items)", () => {
  const ctx = setup();
  const q = (value) => getJson(`${ctx.base}/items?q=${encodeURIComponent(value)}`);

  test("payloads SQLi => 400 y sin datos de usuarios", async () => {
    for (const payload of ["' OR '1'='1", "1=1", "' OR 1=1 --", "x' UNION SELECT * FROM users --", "plan-basico' OR '1'='1"]) {
      const r = await q(payload);
      assert.equal(r.status, 400, payload);
      assert.doesNotMatch(r.text, /ana@correo\.com|admin@correo\.com|"role"/);
    }
  });
  test("q repetido (array) => 400", async () => {
    assert.equal((await getJson(`${ctx.base}/items?q=a&q=b`)).status, 400);
  });
  test("flujo legitimo => 200 con consulta parametrizada", async () => {
    const r = await q("plan-basico");
    assert.equal(r.status, 200);
    assert.equal(r.body.query, "SELECT * FROM items WHERE name = ?");
    assert.deepEqual(r.body.params, ["plan-basico"]);
    assert.deepEqual(r.body.rows, [{ id: 10, name: "plan-basico" }]);
  });
  test("sin coincidencia => 200 con rows vacio", async () => {
    const r = await q("otro");
    assert.equal(r.status, 200);
    assert.deepEqual(r.body.rows, []);
  });
});

describe("V03 SSRF (/fetch)", () => {
  const calls = [];
  const fakeFetch = async (url, init) => {
    calls.push({ url: String(url), init });
    if (String(url).includes("redirige")) return new Response("", { status: 302, headers: { location: "http://127.0.0.1/" } });
    return new Response("<!doctype html><html>Example Domain</html>", { status: 200 });
  };
  const ctx = setup({ fetchImpl: fakeFetch, fetchAllowedHosts: ["example.com", "redirige.example.com"] });
  const f = (url) => getJson(`${ctx.base}/fetch?url=${encodeURIComponent(url)}`);

  test("destinos internos o no permitidos => 403 y sin salida de red", async () => {
    const before = calls.length;
    for (const url of [
      "http://127.0.0.1:4000/health",
      "http://169.254.169.254/latest/meta-data/",
      "https://169.254.169.254/latest/meta-data/",
      "https://127.0.0.1/",
      "https://[::1]/",
      "https://localhost/",
      "https://evil.com/",
      "https://example.com@evil.com/",
      "https://user:pass@example.com/",
      "https://example.com:8443/",
      "file:///etc/passwd",
    ]) {
      assert.equal((await f(url)).status, 403, url);
    }
    assert.equal(calls.length, before, "no debe haberse llamado a fetch");
  });
  test("parametro ausente o invalido => 400", async () => {
    assert.equal((await getJson(`${ctx.base}/fetch`)).status, 400);
    assert.equal((await f("no es una url")).status, 400);
  });
  test("redireccion desde host permitido => 502 (no se sigue)", async () => {
    assert.equal((await f("https://redirige.example.com/")).status, 502);
  });
  test("flujo legitimo https://example.com => 200 text/plain", async () => {
    const r = await f("https://example.com");
    assert.equal(r.status, 200);
    assert.match(r.headers.get("content-type"), /^text\/plain/);
    assert.match(r.text, /Example Domain/);
    assert.equal(calls.at(-1).init.redirect, "manual");
  });
});

describe("V05 Mass Assignment (/register)", () => {
  const ctx = setup();
  const reg = (data) => postJson(`${ctx.base}/register`, data);

  test("role=admin en el body => 201 pero role queda user", async () => {
    const r = await reg({ user: "carlos", role: "admin" });
    assert.equal(r.status, 201);
    assert.equal(r.body.role, "user");
  });
  test("no se puede fijar id ni campos extra", async () => {
    const r = await reg({ user: "mallory", id: 2, role: "admin", isAdmin: true });
    assert.equal(r.status, 201);
    assert.notEqual(r.body.id, 2);
    assert.equal(r.body.isAdmin, undefined);
    const admin = await getJson(`${ctx.base}/profile/2`, { headers: { "x-user-id": "2" } });
    assert.equal(admin.body.user, "admin");
  });
  test("datos invalidos => 400 y duplicado => 409", async () => {
    assert.equal((await reg({ user: "a" })).status, 400);
    assert.equal((await reg({})).status, 400);
    assert.equal((await reg({ user: "maria2", email: "no-es-email" })).status, 400);
    assert.equal((await reg({ user: "ADMIN" })).status, 409);
  });
  test("flujo legitimo => 201 role user", async () => {
    const r = await reg({ user: "maria" });
    assert.equal(r.status, 201);
    assert.equal(r.body.user, "maria");
    assert.equal(r.body.role, "user");
  });
});

describe("V06 Path Traversal (/file)", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "vapt-"));
  const filesDir = path.join(dir, "files");
  fs.mkdirSync(filesDir);
  fs.writeFileSync(path.join(filesDir, "nota.txt"), "contenido publico");
  fs.writeFileSync(path.join(dir, "secret.txt"), "SECRETO-FUERA-DE-FILES");
  const ctx = setup({ filesDir });
  after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const file = (name) => getJson(`${ctx.base}/file?file=${encodeURIComponent(name)}`);

  test("traversal y rutas absolutas => 403 sin filtrar contenido", async () => {
    for (const name of ["../secret.txt", "..\\secret.txt", "../app.js", "....//secret.txt", "/etc/passwd", "C:\\Windows\\win.ini", "nota.txt\0.png", "CON", "nota.txt::$DATA", "."]) {
      const r = await file(name);
      assert.equal(r.status, 403, JSON.stringify(name));
      assert.doesNotMatch(r.text, /SECRETO|require\(/);
    }
    const encoded = await getJson(`${ctx.base}/file?file=%2e%2e%2fsecret.txt`);
    assert.equal(encoded.status, 403);
  });
  test("enlace simbolico hacia fuera de files/ => 403", (t) => {
    const link = path.join(filesDir, "enlace.txt");
    try {
      fs.symlinkSync(path.join(dir, "secret.txt"), link);
    } catch {
      return t.skip("no se pueden crear enlaces simbolicos en este entorno");
    }
    return file("enlace.txt").then((r) => {
      assert.equal(r.status, 403);
      assert.doesNotMatch(r.text, /SECRETO/);
    });
  });
  test("archivo inexistente => 404 sin rutas internas", async () => {
    const r = await file("no-existe.txt");
    assert.equal(r.status, 404);
    assert.doesNotMatch(r.text, /vapt-|ENOENT|[A-Z]:\\/);
  });
  test("flujo legitimo nota.txt => 200", async () => {
    const r = await file("nota.txt");
    assert.equal(r.status, 200);
    assert.equal(r.text, "contenido publico");
  });
  test("flujo legitimo con el directorio files/ real del laboratorio", async () => {
    const real = await startServer();
    try {
      const r = await getJson(`${real.base}/file?file=nota.txt`);
      assert.equal(r.status, 200);
      assert.ok(r.text.length > 0);
      assert.equal((await getJson(`${real.base}/file?file=../app.js`)).status, 403);
    } finally {
      await new Promise((resolve) => real.server.close(resolve));
    }
  });
});

describe("V07 Rate limiting (/login)", () => {
  let clock = 1_000_000;
  const limiter = createRateLimiter({ windowMs: 60_000, max: 5, now: () => clock });
  const ctx = setup({ loginLimiter: limiter });
  const login = (password, user = "admin") => postJson(`${ctx.base}/login`, { user, password });

  test("intentos 1..5 => 401 y el 6to => 429 con Retry-After, incluso con la clave correcta", async () => {
    for (let i = 1; i <= 5; i++) assert.equal((await login(`wrong${i}`)).status, 401, `intento ${i}`);
    const sixth = await login("wrong6");
    assert.equal(sixth.status, 429);
    assert.ok(Number(sixth.headers.get("retry-after")) >= 1);
    assert.equal((await login(ADMIN_PASSWORD)).status, 429);
  });
  test("pasada la ventana, el flujo legitimo vuelve a dar 200 con token", async () => {
    clock += 61_000;
    const r = await login(ADMIN_PASSWORD);
    assert.equal(r.status, 200);
    assert.match(r.body.token, /^[\w-]+\.[\w-]+\.[\w-]+$/);
  });
  test("sin ADMIN_PASSWORD configurada, nadie entra", async () => {
    const other = await startServer({ adminPassword: "" });
    try {
      assert.equal((await postJson(`${other.base}/login`, { user: "admin", password: "" })).status, 401);
    } finally {
      await new Promise((resolve) => other.server.close(resolve));
    }
  });
  test("cuerpo invalido => 400", async () => {
    clock += 61_000;
    assert.equal((await postJson(`${ctx.base}/login`, { user: "admin" })).status, 400);
  });
});

describe("V08 Logging de PII (/support)", () => {
  const lines = [];
  const ctx = setup({ logger: createLogger((level, line) => lines.push({ level, line })) });

  test("el log redacta correo y documento; la respuesta sigue siendo 200", async () => {
    lines.length = 0;
    const r = await postJson(`${ctx.base}/support`, { email: "ana@correo.com", doc: "1001", msg: "ayuda" });
    assert.equal(r.status, 200);
    assert.deepEqual(r.body, { ok: true });
    const out = lines.map((l) => l.line).join("\n");
    assert.match(out, /\[REDACTED_EMAIL\]/);
    assert.match(out, /\[REDACTED_ID\]/);
    assert.match(out, /ayuda/);
    assert.doesNotMatch(out, /ana@correo\.com|1001/);
  });
  test("PII en texto libre, anidada y secretos tambien se redactan", async () => {
    lines.length = 0;
    await postJson(`${ctx.base}/support`, {
      msg: "mi correo es juan@x.com y mi cedula 1234567890, cel 3001234567",
      telefono: "3001234567",
      password: "s3cr3t-pass",
      nested: { card: "4111 1111 1111 1111", authorization: "Bearer abc.def.ghi" },
    });
    const out = lines.map((l) => l.line).join("\n");
    for (const leak of ["juan@x.com", "1234567890", "3001234567", "s3cr3t-pass", "4111", "abc.def.ghi"]) {
      assert.ok(!out.includes(leak), `se filtro ${leak}`);
    }
  });
  test("cuerpo JSON malformado => 400 y sin stack en la respuesta", async () => {
    const res = await fetch(`${ctx.base}/support`, { method: "POST", headers: { "content-type": "application/json" }, body: "{malo" });
    assert.equal(res.status, 400);
    assert.doesNotMatch(await res.text(), /at |node_modules/);
  });
});

describe("V09 IDOR (/profile/:id)", () => {
  const ctx = setup();
  const profile = (id, headers = {}) => getJson(`${ctx.base}/profile/${id}`, { headers });

  test("usuario 1 pidiendo el perfil 2 => 403 (aunque envie x-user-role: admin)", async () => {
    assert.equal((await profile(2, { "x-user-id": "1", "x-user-role": "user" })).status, 403);
    const spoof = await profile(2, { "x-user-id": "1", "x-user-role": "admin" });
    assert.equal(spoof.status, 403);
    assert.doesNotMatch(spoof.text, /admin@correo\.com|2002/);
  });
  test("sin identidad o con identidad invalida => 401", async () => {
    assert.equal((await profile(1)).status, 401);
    assert.equal((await profile(1, { "x-user-id": "abc" })).status, 401);
    assert.equal((await profile(1, { "x-user-id": "999" })).status, 401);
  });
  test("un usuario no puede enumerar ids inexistentes (403, no 404)", async () => {
    assert.equal((await profile(99, { "x-user-id": "1" })).status, 403);
  });
  test("flujo legitimo: el dueño ve su perfil => 200", async () => {
    const r = await profile(1, { "x-user-id": "1", "x-user-role": "user" });
    assert.equal(r.status, 200);
    assert.equal(r.body.id, 1);
  });
  test("flujo legitimo: admin (rol del servidor) ve el perfil 1 => 200 y 404 si no existe", async () => {
    assert.equal((await profile(1, { "x-user-id": "2" })).status, 200);
    assert.equal((await profile(99, { "x-user-id": "2" })).status, 404);
  });
});

describe("V10 Hardcoded credentials (/admin-check)", () => {
  const ctx = setup();
  const check = (headers = {}) => getJson(`${ctx.base}/admin-check`, { headers });

  test("sin clave o con clave incorrecta => 401 y no se filtra ningun secreto", async () => {
    for (const headers of [{}, { "x-api-key": "incorrecta" }, { "x-api-key": "" }]) {
      const r = await check(headers);
      assert.equal(r.status, 401);
      assert.doesNotMatch(r.text, new RegExp(API_KEY));
      assert.equal(r.body.keyUsed, undefined);
    }
  });
  test("flujo legitimo con la clave de process.env => 200 sin devolver la clave", async () => {
    const r = await check({ "x-api-key": API_KEY });
    assert.equal(r.status, 200);
    assert.deepEqual(r.body, { status: "authorized" });
  });
  test("sin ADMIN_API_KEY configurada, ninguna clave es valida", async () => {
    const other = await startServer({ adminApiKey: "" });
    try {
      assert.equal((await getJson(`${other.base}/admin-check`, { headers: { "x-api-key": "" } })).status, 401);
    } finally {
      await new Promise((resolve) => other.server.close(resolve));
    }
  });
  test("el codigo fuente no contiene secretos quemados y lee process.env", () => {
    const root = path.join(__dirname, "..");
    const sources = ["app.js", ...fs.readdirSync(path.join(root, "lib")).map((f) => path.join("lib", f))];
    const oldKey = "demo-lab-" + "key-no-prod";
    const weakPassword = "123" + "456";
    for (const rel of sources) {
      const text = fs.readFileSync(path.join(root, rel), "utf8");
      assert.ok(!text.includes(oldKey), `${rel} contiene la clave quemada`);
      assert.ok(!text.includes(weakPassword), `${rel} contiene una contraseña quemada`);
    }
    assert.match(fs.readFileSync(path.join(root, "app.js"), "utf8"), /process\.env\.ADMIN_API_KEY/);
  });
});
