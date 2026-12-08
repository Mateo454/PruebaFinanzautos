"use strict";

const crypto = require("node:crypto");
const path = require("node:path");
const express = require("express");

const { createLogger } = require("./lib/redact");
const { createRateLimiter } = require("./lib/rate-limit");
const jwt = require("./lib/jwt");
const { parseSafeXml } = require("./lib/xml-guard");
const { HttpError, safeEqual, assertAllowedUrl, readConfinedFile } = require("./lib/guards");

const SEED_USERS = [
  { id: 1, user: "ana", role: "user", email: "ana@correo.com", doc: "1001" },
  { id: 2, user: "admin", role: "admin", email: "admin@correo.com", doc: "2002" }
];

// Hace las veces de tabla en la base de datos del laboratorio.
const ITEMS = [{ id: 10, name: "plan-basico" }];
const ITEM_NAME_RE = /^[\p{L}\p{N} _.-]{0,64}$/u;
const USER_NAME_RE = /^[A-Za-z0-9_.-]{3,32}$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const NUMERIC_ID_RE = /^\d{1,9}$/;
const DEFAULT_FETCH_HOSTS = ["example.com"];

function parseHosts(raw) {
  const hosts = raw.split(",").map((h) => h.trim().toLowerCase()).filter(Boolean);
  return hosts.length > 0 ? hosts : DEFAULT_FETCH_HOSTS;
}

// V10: secretos y configuración salen del entorno. Las opciones están para inyectarlos en los tests.
function createApp(options = {}) {
  const log = options.logger ?? createLogger();
  const adminApiKey = options.adminApiKey ?? process.env.ADMIN_API_KEY ?? "";
  const adminPassword = options.adminPassword ?? process.env.ADMIN_PASSWORD ?? "";
  const allowedHosts = options.fetchAllowedHosts ?? parseHosts(process.env.FETCH_ALLOWED_HOSTS ?? "");
  const fetchImpl = options.fetchImpl ?? fetch;
  const filesDir = options.filesDir ?? path.join(__dirname, "files");
  const loginLimiter = options.loginLimiter ?? createRateLimiter({ windowMs: 60_000, max: 5 });

  const clock = options.now ?? Date.now;
  // Si JWT_SECRET falta o es corta, firmamos con uno aleatorio que muere con el proceso.
  let jwtSecret = options.jwtSecret ?? process.env.JWT_SECRET ?? "";
  if (jwtSecret.length < 32) {
    if (jwtSecret) log.warn("JWT_SECRET demasiado corta (min 32): se usa un secreto efimero");
    else log.warn("JWT_SECRET no configurada: se usa un secreto efimero por proceso");
    jwtSecret = crypto.randomBytes(32).toString("hex");
  }

  const users = SEED_USERS.map((u) => ({ ...u }));
  let nextId = users.length + 1;

  if (!adminApiKey) log.warn("ADMIN_API_KEY no configurada: /admin-check rechazara toda solicitud");
  if (!adminPassword) log.warn("ADMIN_PASSWORD no configurada: /login rechazara toda solicitud");

  const app = express();
  app.use(express.json());
  app.use(express.text({ type: ["application/xml", "text/xml"], limit: "32kb" }));

  app.get("/health", (_req, res) => {
    res.json({ status: "ok", lab: "vapt-lab" });
  });

  // V01: q pasa por una lista blanca y viaja como parámetro, nunca pegado al SQL.
  app.get("/items", (req, res) => {
    const q = req.query.q ?? "";
    if (typeof q !== "string" || !ITEM_NAME_RE.test(q)) {
      return res.status(400).json({ error: "parametro q invalido" });
    }
    const sql = q ? "SELECT * FROM items WHERE name = ?" : "SELECT * FROM items";
    const params = q ? [q] : [];
    // Esto hace de driver. q se compara como valor y nunca se interpreta como SQL.
    const rows = q ? ITEMS.filter((item) => item.name === q) : ITEMS;
    res.json({ query: sql, params, rows });
  });

  // V03: solo https hacia los hosts de la lista, y sin seguir redirecciones.
  app.get("/fetch", async (req, res) => {
    const target = assertAllowedUrl(req.query.url, allowedHosts); // lanza 400 o 403
    try {
      const r = await fetchImpl(target, { redirect: "manual", signal: AbortSignal.timeout(5000) });
      if (r.status >= 300 && r.status < 400) {
        return res.status(502).json({ error: "redireccion no permitida" });
      }
      const text = await r.text();
      res.status(200).type("text/plain").set("X-Content-Type-Options", "nosniff").send(text.slice(0, 300));
    } catch (err) {
      log.warn("fetch fallido:", err.name);
      res.status(502).json({ error: "no se pudo obtener el recurso" });
    }
  });

  // V04: rechazamos cualquier DTD o entidad.
  app.post("/xml", (req, res) => {
    const parsed = parseSafeXml(typeof req.body === "string" ? req.body : "");
    res.json({ parsed });
  });

  // V05: del body solo tomamos user, email y doc. El id y el rol los decide el servidor.
  app.post("/register", (req, res) => {
    const { user, email, doc } = req.body ?? {};
    if (typeof user !== "string" || !USER_NAME_RE.test(user)) {
      return res.status(400).json({ error: "user invalido" });
    }
    if (email !== undefined && (typeof email !== "string" || email.length > 254 || !EMAIL_RE.test(email))) {
      return res.status(400).json({ error: "email invalido" });
    }
    if (doc !== undefined && !/^\d{4,20}$/.test(String(doc))) {
      return res.status(400).json({ error: "doc invalido" });
    }
    if (users.some((u) => u.user.toLowerCase() === user.toLowerCase())) {
      return res.status(409).json({ error: "usuario ya existe" });
    }
    const newUser = { id: nextId++, user, role: "user" };
    if (email !== undefined) newUser.email = email;
    if (doc !== undefined) newUser.doc = String(doc);
    users.push(newUser);
    res.status(201).json(newUser);
  });

  // V06: solo nombres de archivo simples, y la ruta final no puede salir de files/.
  app.get("/file", (req, res) => {
    const content = readConfinedFile(filesDir, req.query.file ?? "nota.txt"); // lanza 400, 403 o 404
    res.type("text/plain").set("X-Content-Type-Options", "nosniff").send(content);
  });

  // V07: cinco intentos por minuto por IP. V10: la contraseña sale del entorno.
  app.post("/login", loginLimiter, (req, res) => {
    const { user, password } = req.body ?? {};
    if (typeof user !== "string" || typeof password !== "string") {
      return res.status(400).json({ error: "user y password requeridos" });
    }
    if (adminPassword && user === "admin" && safeEqual(password, adminPassword)) {
      // V02: JWT HS256 que vence a los 15 minutos y lleva iss y aud.
      const admin = users.find((u) => u.user === "admin");
      return res.json({ token: jwt.sign({ sub: String(admin.id), role: admin.role }, jwtSecret, { now: clock }) });
    }
    res.status(401).json({ error: "credenciales invalidas" });
  });

  // V02: el rol lo leemos de nuestra lista de usuarios, no del token.
  app.get("/me", (req, res) => {
    const m = /^Bearer ([A-Za-z0-9._-]+)$/.exec(req.get("authorization") ?? "");
    if (!m) return res.status(401).json({ error: "token requerido" });
    let claims;
    try {
      claims = jwt.verify(m[1], jwtSecret, { algorithms: ["HS256"], now: clock });
    } catch {
      return res.status(401).json({ error: "token invalido" });
    }
    const user = users.find((u) => String(u.id) === String(claims.sub));
    if (!user) return res.status(401).json({ error: "token invalido" });
    res.json({ id: user.id, user: user.user, role: user.role });
  });

  // V08: el logger tapa los datos personales antes de escribir. Ver lib/redact.js.
  app.post("/support", (req, res) => {
    log.info("SUPPORT:", req.body);
    res.json({ ok: true });
  });

  // V09: cada usuario ve solo su perfil y el admin ve todos. En el laboratorio la identidad
  // llega en x-user-id. En producción tendría que salir de un token verificado.
  app.get("/profile/:id", (req, res) => {
    const requesterId = req.get("x-user-id");
    if (!requesterId || !NUMERIC_ID_RE.test(requesterId)) {
      return res.status(401).json({ error: "identidad requerida" });
    }
    const requester = users.find((u) => String(u.id) === requesterId);
    if (!requester) return res.status(401).json({ error: "identidad invalida" });

    const targetId = req.params.id;
    if (!NUMERIC_ID_RE.test(targetId)) return res.status(400).json({ error: "id invalido" });
    if (requester.role !== "admin" && String(requester.id) !== targetId) {
      return res.status(403).json({ error: "acceso denegado" });
    }
    const found = users.find((u) => String(u.id) === targetId);
    if (!found) return res.status(404).json({ error: "no encontrado" });
    res.json(found);
  });

  // V10: la clave sale de ADMIN_API_KEY y se compara en tiempo constante.
  app.get("/admin-check", (req, res) => {
    const provided = req.get("x-api-key") ?? "";
    if (!adminApiKey || !safeEqual(provided, adminApiKey)) {
      return res.status(401).json({ error: "no autorizado" });
    }
    res.json({ status: "authorized" });
  });

  // Al cliente nunca le llegan stacks ni rutas internas.
  app.use((err, _req, res, _next) => {
    if (err instanceof HttpError) return res.status(err.status).json({ error: err.message });
    if (err.status && err.status < 500) return res.status(err.status).json({ error: "solicitud invalida" });
    log.error("error no controlado:", err);
    res.status(500).json({ error: "error interno" });
  });

  return app;
}

if (require.main === module) {
  const port = Number(process.env.PORT) || 4000;
  // Por defecto solo escucha en local. En Docker se usa HOST=0.0.0.0 y el puerto se publica solo en 127.0.0.1.
  const host = process.env.HOST || "127.0.0.1";
  createApp().listen(port, host, () => {
    console.log(`VAPT lab escuchando en http://${host}:${port}`);
  });
}

module.exports = { createApp };
