"use strict";

// V07: limita intentos por IP con una ventana deslizante. Con los valores por defecto pasan
// cinco intentos por minuto. El sexto recibe 429 hasta que el más viejo salga de la ventana.
function createRateLimiter({ windowMs = 60_000, max = 5, now = Date.now, keyFn = (req) => req.ip } = {}) {
  const hits = new Map(); // por cada clave, los instantes (ms) de sus intentos recientes

  return function rateLimit(req, res, next) {
    const t = now();
    const key = String(keyFn(req));
    const recent = (hits.get(key) ?? []).filter((ts) => ts > t - windowMs);

    if (recent.length >= max) {
      const retryAfter = Math.max(1, Math.ceil((recent[0] + windowMs - t) / 1000));
      hits.set(key, recent);
      res.set("Retry-After", String(retryAfter));
      return res.status(429).json({ error: "demasiados intentos", retryAfterSeconds: retryAfter });
    }

    recent.push(t);
    hits.set(key, recent);

    // Limpieza para que el mapa no crezca sin límite con muchas IPs distintas.
    if (hits.size > 10_000) {
      for (const [k, stamps] of hits) {
        if (stamps[stamps.length - 1] <= t - windowMs) hits.delete(k);
      }
    }
    next();
  };
}

module.exports = { createRateLimiter };
