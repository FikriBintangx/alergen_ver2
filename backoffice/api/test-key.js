// Vercel Serverless API: POST /api/test-key
// Tests whether an AI provider API key & model is active/valid without exposing CORS issues.

const DEFAULTS = {
  gemini: 'https://generativelanguage.googleapis.com/v1beta',
  openai: 'https://api.openai.com/v1',
  anthropic: 'https://api.anthropic.com/v1',
  openrouter: 'https://openrouter.ai/api/v1',
  groq: 'https://api.groq.com/openai/v1',
  deepseek: 'https://api.deepseek.com/v1',
};

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, message: 'Method not allowed' });
  }

  const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const provider = String(body.provider || 'gemini').toLowerCase().trim();
  const model = String(body.model || '').trim();
  const apiKey = String(body.api_key || '').trim();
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
      const url = `${baseUrl}/models/${encodeURIComponent(targetModel)}?key=${encodeURIComponent(apiKey)}`;
      resp = await fetch(url, { method: 'GET' });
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
