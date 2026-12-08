const express = require('express');
const jwt = require('jsonwebtoken');

const PORT = process.env.PORT || 3000;
// Sin JWT_SECRET en el entorno, las rutas protegidas responden 401 a todo.
const JWT_SECRET = process.env.JWT_SECRET;
const NAME_RE = /^[\p{L}\p{N} _.-]{1,64}$/u;

const app = express();
app.use(express.json({ limit: '10kb' }));

const items = [{ id: 1, name: 'plan-basico' }];

function requireAuth(req, res, next) {
  const match = /^Bearer ([A-Za-z0-9._-]+)$/.exec(req.get('authorization') || '');
  if (!match || !JWT_SECRET) return res.status(401).json({ error: 'no autorizado' });
  try {
    req.user = jwt.verify(match[1], JWT_SECRET, { algorithms: ['HS256'] });
    return next();
  } catch {
    return res.status(401).json({ error: 'no autorizado' });
  }
}

app.get('/', (_req, res) => {
  res.json({ service: 'FinanzautosPrueba', status: 'ok' });
});

app.get('/health', (_req, res) => {
  res.json({ status: 'ok' });
});

app.get('/api/items', requireAuth, (_req, res) => {
  res.json(items);
});

app.post('/api/items', requireAuth, (req, res) => {
  const name = req.body && req.body.name;
  if (typeof name !== 'string' || !NAME_RE.test(name)) {
    return res.status(400).json({ error: 'name invalido' });
  }
  const item = { id: items.length + 1, name };
  items.push(item);
  res.status(201).json(item);
});

if (require.main === module) {
  app.listen(PORT, () => {
    console.log(`Server running on http://localhost:${PORT}`);
  });
}

module.exports = { app };
