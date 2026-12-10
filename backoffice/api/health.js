// Vercel Serverless API: GET /api/health
// Lightweight readiness probe for the apps: reports whether the API key bank has Active AI configs.
// Never returns keys, models or providers.
const { getActiveConfigs } = require('./_keys');

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'GET') return res.status(405).json({ ok: false, message: 'Method not allowed' });

  try {
    const configs = await getActiveConfigs();
    return res.status(200).json({ ok: true, aiReady: configs.length > 0, activeCount: configs.length });
  } catch (_) {
    return res.status(200).json({ ok: true, aiReady: false, activeCount: 0 });
  }
};
