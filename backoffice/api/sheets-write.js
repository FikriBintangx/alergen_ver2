// Vercel Serverless API: POST /api/sheets-write
// Forwards backoffice writes (replace_sheet / upsert) to a Google Apps Script Web App attached to the Sheet.

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });

  const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const webhookUrl = String(process.env.GAS_WEBHOOK_URL || body.webhook_url || '').trim();
  const tabId = String(body.tabId || '').trim();
  const rows = Array.isArray(body.rows) ? body.rows : null;
  const headers = Array.isArray(body.headers) ? body.headers : null;

  if (!tabId || !rows) {
    return res.status(400).json({ ok: false, message: 'tabId dan rows wajib diisi.' });
  }
  if (!webhookUrl) {
    return res.status(200).json({ ok: false, needs_webhook: true, message: 'GAS_WEBHOOK_URL belum diset.' });
  }

  try {
    const resp = await fetch(webhookUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      redirect: 'follow',
      body: JSON.stringify({
        action: 'replace_sheet',
        tabId,
        headers,
        rows,
      }),
    });
    const text = await resp.text();
    let parsed = {};
    try { parsed = JSON.parse(text); } catch (_) {}
    if (resp.ok && parsed.ok !== false) {
      return res.status(200).json({ ok: true, synced_to_sheets: true, message: 'Tersinkron ke Google Sheets!' });
    }
    return res.status(200).json({ ok: false, message: parsed.error || `HTTP ${resp.status}` });
  } catch (err) {
    return res.status(200).json({ ok: false, message: String(err.message || err) });
  }
};
