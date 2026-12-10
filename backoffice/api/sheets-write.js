// Vercel Serverless API: POST /api/sheets-write  (admin)
// 8_API_Keys -> private Vercel Edge Config key bank (keys never written to GitHub or public files).
// Masked/empty api_key values in the payload keep the key already stored for that row id.
const { readKeyBank, writeKeyBank, KEY_HEADERS, KEY_COL, isMasked, findStoredKey } = require('./_keys');
const { requireAdmin } = require('./_auth');

module.exports = async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });
  if (!requireAdmin(req, res)) return;

  let body;
  try {
    body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : req.body || {};
  } catch (_) {
    return res.status(400).json({ ok: false, message: 'Body JSON tidak valid.' });
  }
  const tabId = String(body.tabId || '').trim();
  const rows = Array.isArray(body.rows) ? body.rows : null;
  if (!tabId || !rows) return res.status(400).json({ ok: false, message: 'tabId dan rows wajib diisi.' });

  if (tabId !== '8_API_Keys') {
    return res.status(200).json({ ok: true, synced_to_sheets: false, message: 'Tersimpan lokal di browser.' });
  }

  try {
    const current = await readKeyBank();
    const next = rows.map((r) => {
      const row = KEY_HEADERS.map((_, i) => String((Array.isArray(r) ? r[i] : '') ?? '').trim());
      if (!row[KEY_COL] || isMasked(row[KEY_COL])) row[KEY_COL] = findStoredKey(current, row[0]);
      return row;
    });
    await writeKeyBank({ headers: KEY_HEADERS, rows: next });
    return res.status(200).json({ ok: true, synced_to_sheets: true, message: `Tersimpan aman di key bank (${next.length} key).` });
  } catch (err) {
    return res.status(200).json({ ok: false, message: String(err.message || err) });
  }
};
