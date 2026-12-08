"use strict";

// V08: limpia datos personales y secretos antes de escribir al log (Ley 1581 de 2012).
// Todos los niveles del logger pasan por aquí.

const TOKENS = {
  email: "[REDACTED_EMAIL]",
  id: "[REDACTED_ID]",
  phone: "[REDACTED_PHONE]",
  card: "[REDACTED_CARD]",
  secret: "[REDACTED_SECRET]",
  name: "[REDACTED_NAME]",
  address: "[REDACTED_ADDRESS]",
};

// Si el nombre de la clave coincide, se tapa el valor entero. Las claves se comparan en
// minúsculas y sin signos, así "X-Api-Key" y "apikey" son lo mismo.
const KEY_RULES = [
  ["email", /^(e?mail|correo|correoelectronico|emailaddress)$/],
  ["id", /^(doc|documento|numerodocumento|numdocumento|cedula|cc|nit|identificacion|idnumber|nationalid|ssn|dni|passport|pasaporte)$/],
  ["phone", /^(phone|telefono|celular|movil|mobile|tel|cel)$/],
  ["card", /^(card|cardnumber|numerotarjeta|tarjeta|pan|cvv|cvc)$/],
  ["secret", /(password|passwd|pwd|secret|token|apikey|authorization|cookie|credential|privatekey)/],
  ["name", /^(nombre|nombres|apellido|apellidos|nombrecompleto|fullname|firstname|lastname)$/],
  ["address", /^(direccion|address|domicilio)$/],
];

// Para texto libre como mensajes, JSON ya serializado y stacks. El orden importa. Los patrones
// más específicos van primero y el de números sueltos queda al final.
const TEXT_RULES = [
  [/\beyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]*/g, TOKENS.secret],
  [/\bBearer\s+[A-Za-z0-9._~+\/=-]+/gi, `Bearer ${TOKENS.secret}`],
  [/\b(password|passwd|pwd|secret|token|api[_-]?key)(["']?\s*[=:]\s*)("[^"]*"|'[^']*'|[^\s,;&}"']+)/gi, (_m, k, sep) => `${k}${sep}${TOKENS.secret}`],
  [/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi, TOKENS.email],
  [/\b(?:\d[ -]?){13,19}\b/g, TOKENS.card],
  [/(?:\+?57[\s-]?)?\b3\d{2}[\s-]?\d{3}[\s-]?\d{4}\b/g, TOKENS.phone],
  [/\b(c[eé]dula|cc|nit|documento|doc|identificaci[oó]n)\b([^\d\n]{0,15})(\d[\d.-]{2,})/gi, (_m, w, gap) => `${w}${gap}${TOKENS.id}`],
  [/\b\d{1,3}(?:\.\d{3}){2,3}\b|\b\d{6,12}\b/g, TOKENS.id],
];

function normalizeKey(key) {
  return String(key).toLowerCase().replace(/[^a-z0-9]/g, "");
}

function tokenForKey(key) {
  const k = normalizeKey(key);
  for (const [kind, re] of KEY_RULES) {
    if (re.test(k)) return TOKENS[kind];
  }
  return null;
}

function redactText(text) {
  let out = String(text);
  for (const [re, replacement] of TEXT_RULES) out = out.replace(re, replacement);
  return out;
}

function redactPii(value, depth = 0, path = new Set()) {
  if (value === null || value === undefined || typeof value === "boolean") return value;
  if (typeof value === "string") return redactText(value);
  if (typeof value === "number" || typeof value === "bigint") {
    const s = String(value);
    const r = redactText(s);
    return r === s ? value : r;
  }
  if (typeof value !== "object") return String(value);
  if (value instanceof Date) return value.toISOString();
  if (value instanceof Error) {
    return { name: value.name, message: redactText(value.message), stack: redactText(value.stack ?? "") };
  }
  if (path.has(value)) return "[Circular]";
  if (depth > 6) return "[Truncated]";

  path.add(value);
  let out;
  if (Array.isArray(value)) {
    out = value.map((item) => redactPii(item, depth + 1, path));
  } else {
    out = {};
    for (const [k, v] of Object.entries(value)) {
      const token = tokenForKey(k);
      out[k] = token !== null ? token : redactPii(v, depth + 1, path);
    }
  }
  path.delete(value);
  return out;
}

const LEVELS = ["debug", "info", "warn", "error"];

function formatArg(arg) {
  const safe = redactPii(arg);
  return typeof safe === "string" ? safe : (JSON.stringify(safe) ?? String(safe));
}

// Por defecto escribe en console[level]. Los tests pasan su propio sink para capturar las líneas.
function createLogger(sink) {
  const write = sink ?? ((level, line) => console[level](line));
  const logger = {};
  for (const level of LEVELS) {
    logger[level] = (...args) => write(level, args.map(formatArg).join(" "));
  }
  logger.log = logger.info;
  return logger;
}

const defaultLogger = createLogger();

function logSafe(level, ...args) {
  if (!LEVELS.includes(level)) throw new Error(`nivel de log invalido: ${level}`);
  defaultLogger[level](...args);
}

module.exports = { redactPii, redactText, createLogger, logSafe, LEVELS, TOKENS };
