// Vercel Serverless API: GET /api/keys  (admin)
// Returns the API key bank with every key masked (••••last4). Raw keys never leave the server.
const { readKeyBank, maskBank } = require('./_keys');
const { requireAdmin } = require('./_auth');

module.exports = async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
  if (req.method !== 'GET') return res.status(405).json({ ok: false, message: 'Method not allowed' });
  if (!requireAdmin(req, res)) return;
  try {
    const bank = await readKeyBank();
    return res.status(200).json({ ok: true, ...maskBank(bank) });
  } catch (err) {
    return res.status(502).json({ ok: false, message: String(err.message || err) });
  }
};
