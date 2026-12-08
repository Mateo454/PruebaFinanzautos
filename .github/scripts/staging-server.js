"use strict";
// Levanta la app de src/ para el DAST y escribe una línea por petición con método, ruta y estado.
// openapi-coverage.js mide la cobertura con esas líneas, así que solo cuenta lo que de verdad llegó.

const express = require("express");
const { app } = require("../../src/index.js");

const port = Number(process.env.PORT) || 3000;
const outer = express();
outer.use((req, res, next) => {
  res.on("finish", () => console.log(`ACCESS ${req.method} ${req.path} ${res.statusCode}`));
  next();
});
outer.use(app);
outer.listen(port, "127.0.0.1", () => console.log(`staging listo en http://127.0.0.1:${port}`));
