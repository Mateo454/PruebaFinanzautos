"use strict";

// V04: cualquier documento con DTD se rechaza. Sin DTD no hay entidades externas ni expansiones
// tipo billion laughs. Solo pasa XML pequeño y bien formado.

const { HttpError } = require("./guards");

const MAX_BYTES = 16 * 1024;
const FORBIDDEN_RE = /<!\s*(DOCTYPE|ENTITY|ELEMENT|ATTLIST|NOTATION)|<!\[CDATA\[|<\?(?!xml\s)/i;
const ENTITY_REF_RE = /&(?!(?:amp|lt|gt|quot|apos);|#\d{1,6};|#x[0-9a-fA-F]{1,5};)[^;\s]*;?/;

function parseSafeXml(raw) {
  if (typeof raw !== "string" || raw.trim() === "") throw new HttpError(400, "xml requerido");
  if (Buffer.byteLength(raw) > MAX_BYTES) throw new HttpError(413, "xml demasiado grande");
  if (FORBIDDEN_RE.test(raw)) throw new HttpError(400, "xml con DTD o entidades no permitido");
  if (ENTITY_REF_RE.test(raw)) throw new HttpError(400, "xml con entidades no permitido");

  // No es un parser completo. Solo revisa que las etiquetas cierren y que haya una sola raíz.
  const stripped = raw.replace(/^\s*<\?xml[^>]*\?>/i, "").replace(/<!--[\s\S]*?-->/g, "");
  const tagRe = /<(\/?)([A-Za-z_][\w.:-]*)([^<>]*?)(\/?)>/g;
  const stack = [];
  let roots = 0;
  let last = 0;
  let m;
  while ((m = tagRe.exec(stripped))) {
    if (stripped.slice(last, m.index).trim() !== "" && stack.length === 0) throw new HttpError(400, "xml mal formado");
    last = tagRe.lastIndex;
    const [, close, name, , selfClose] = m;
    if (close) {
      if (stack.pop() !== name) throw new HttpError(400, "xml mal formado");
    } else if (!selfClose) {
      if (stack.length === 0) roots++;
      stack.push(name);
    } else if (stack.length === 0) {
      roots++;
    }
    if (stack.length > 50 || roots > 1) throw new HttpError(400, "xml mal formado");
  }
  if (stack.length !== 0 || roots !== 1 || stripped.slice(last).trim() !== "") throw new HttpError(400, "xml mal formado");
  return stripped.trim();
}

module.exports = { parseSafeXml, MAX_BYTES };
