// Vercel Serverless API: POST /api/test-key
// Tests whether an AI provider API key & model is active/valid without exposing CORS issues.

const { DEFAULTS, readKeyBank, findStoredKey, isMasked } = require('./_keys');
const { requireAdmin } = require('./_auth');

module.exports = async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, message: 'Method not allowed' });
  }

  if (!requireAdmin(req, res)) return;

  let body;
  try {
    body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  } catch (_) {
    return res.status(400).json({ ok: false, message: 'Body JSON tidak valid.' });
  }
  const provider = String(body.provider || 'gemini').toLowerCase().trim();
  const model = String(body.model || '').trim();
  let apiKey = String(body.api_key || '').trim();
  // Masked / empty key -> test the key already stored server-side for this row id.
  if ((!apiKey || isMasked(apiKey)) && body.id) {
    try {
      apiKey = findStoredKey(await readKeyBank(), body.id);
    } catch (_) {
      apiKey = '';
    }
  }
  if (isMasked(apiKey)) apiKey = '';
  const baseUrl = String(body.base_url || DEFAULTS[provider] || '').replace(/\/+$/, '');

  if (!apiKey) {
    return res.status(400).json({ ok: false, message: 'API Key masih kosong.' });
  }
  if (!baseUrl) {
    return res.status(400).json({ ok: false, message: 'Base URL tidak valid.' });
  }

  const t0 = Date.now();
  try {
    let resp;
    if (provider === 'gemini') {
      const targetModel = model || 'gemini-2.5-flash';
      // Real 1-token generate (model metadata GET does not reveal quota / rate limits).
      const url = `${baseUrl}/models/${encodeURIComponent(targetModel)}:generateContent?key=${encodeURIComponent(apiKey)}`;
      resp = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          contents: [{ role: 'user', parts: [{ text: 'ping' }] }],
          generationConfig: { maxOutputTokens: 1 },
        }),
      });
    } else if (provider === 'anthropic') {
      resp = await fetch(`${baseUrl}/messages`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
        },
        body: JSON.stringify({
          model: model || 'claude-sonnet-4-20250514',
          max_tokens: 4,
          messages: [{ role: 'user', content: 'ping' }],
        }),
      });
    } else {
      resp = await fetch(`${baseUrl}/models`, {
        method: 'GET',
        headers: {
          Authorization: `Bearer ${apiKey}`,
        },
      });
    }

    const latencyMs = Date.now() - t0;
    if (resp.ok) {
      return res.status(200).json({
        ok: true,
        status: resp.status,
        latency_ms: latencyMs,
        message: `Aktif (${provider}${model ? ` · ${model}` : ''}) — ${latencyMs}ms`,
      });
    }
    let detail = '';
    try {
      const errJson = await resp.json();
      detail = errJson?.error?.message || errJson?.message || '';
    } catch (_) {}
    return res.status(200).json({
      ok: false,
      status: resp.status,
      latency_ms: latencyMs,
      message: `Gagal HTTP ${resp.status}${detail ? `: ${detail.slice(0, 120)}` : ''}`,
    });
  } catch (err) {
    return res.status(200).json({
      ok: false,
      status: 0,
      latency_ms: Date.now() - t0,
      message: `Error koneksi: ${String(err.message || err).slice(0, 120)}`,
    });
  }
};
