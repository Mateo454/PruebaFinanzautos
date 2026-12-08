const express = require("express");
const fs = require("fs");
const path = require("path");

const app = express();
app.use(express.json());
app.use(express.text({ type: ["application/xml", "text/xml"] }));

// V10: Credencial de ejemplo quemada en código (luego se mueve a process.env)
const ADMIN_API_KEY = "demo-lab-key-no-prod";

const users = [
  { id: 1, user: "ana", role: "user", email: "ana@correo.com", doc: "1001" },
  { id: 2, user: "admin", role: "admin", email: "admin@correo.com", doc: "2002" }
];

app.get("/health", (_req, res) => {
  res.json({ status: "ok", lab: "vapt-lab" });
});

// V01: SQLi simulado en parámetro GET
app.get("/items", (req, res) => {
  const filter = req.query.q || "";
  const querySimulada = `SELECT * FROM items WHERE name = '${filter}'`;
  if (filter.includes("' OR '1'='1") || filter.includes("1=1")) {
    return res.json({ query: querySimulada, rows: users });
  }
  res.json({ query: querySimulada, rows: [{ id: 10, name: "plan-basico" }] });
});

// V03: SSRF básico sin validación de destino
app.get("/fetch", async (req, res) => {
  const target = req.query.url;
  try {
    const r = await fetch(target);
    const text = await r.text();
    res.status(200).send(text.slice(0, 300));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// V04: Lectura de XML sin validar entidades/etiquetas peligrosas
app.post("/xml", (req, res) => {
  const body = String(req.body || "");
  if (body.includes("<!ENTITY") || body.includes("SYSTEM")) {
    return res.json({ parsed: "XXE detectado en PoC: acceso a recurso externo/local" });
  }
  res.json({ parsed: body });
});

// V05: Mass Assignment (acepta role en el body)
app.post("/register", (req, res) => {
  const newUser = { id: users.length + 1, ...req.body };
  users.push(newUser);
  res.status(201).json(newUser);
});

// V06: Path Traversal con parámetro file=
app.get("/file", (req, res) => {
  const file = req.query.file || "nota.txt";
  const fullPath = path.join(__dirname, "files", file);
  try {
    res.type("text/plain").send(fs.readFileSync(fullPath, "utf8"));
  } catch (err) {
    res.status(404).send(err.message);
  }
});

// V07: Login sin rate limit
let loginAttempts = 0;
app.post("/login", (req, res) => {
  loginAttempts += 1;
  const { user, password } = req.body || {};
  if (user === "admin" && password === "123456") {
    return res.json({ token: "jwt-demo-token", attempts: loginAttempts });
  }
  res.status(401).json({ error: "credenciales invalidas", attempts: loginAttempts });
});

// V08: Logging de PII en texto plano
app.post("/support", (req, res) => {
  console.log("PII LOG:", JSON.stringify(req.body));
  res.json({ ok: true });
});

// V09: IDOR sin validar propietario
app.get("/profile/:id", (req, res) => {
  const found = users.find((u) => String(u.id) === String(req.params.id));
  if (!found) return res.status(404).json({ error: "no encontrado" });
  res.json(found);
});

app.get("/admin-check", (req, res) => {
  res.json({ keyUsed: req.headers["x-api-key"] || ADMIN_API_KEY });
});

app.listen(4000, "127.0.0.1", () => {
  console.log("VAPT lab escuchando en http://127.0.0.1:4000");
});