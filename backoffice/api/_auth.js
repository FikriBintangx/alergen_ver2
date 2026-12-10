// Shared (server-only): admin gate for backoffice write/sensitive endpoints.
const crypto = require('crypto');

function requireAdmin(req, res) {
  const expected = String(process.env.BACKOFFICE_ADMIN_TOKEN || '');
  if (!expected) {
    res.status(503).json({ ok: false, message: 'BACKOFFICE_ADMIN_TOKEN belum diset di Vercel.' });
    return false;
  }
  const given = String(req.headers['x-admin-token'] || '');
  const a = crypto.createHash('sha256').update(given).digest();
  const b = crypto.createHash('sha256').update(expected).digest();
  if (!given || !crypto.timingSafeEqual(a, b)) {
    res.status(401).json({ ok: false, message: 'Password admin salah atau belum diisi.' });
    return false;
  }
  return true;
}

module.exports = { requireAdmin };
