// Vercel Serverless API: POST /api/key-quota
// Checks remaining quota / credits / rate-limit headers for a given provider API key.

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
  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });

  const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const provider = String(body.provider || 'gemini').toLowerCase().trim();
  const model = String(body.model || '').trim();
  const apiKey = String(body.api_key || '').trim();
  const baseUrl = String(body.base_url || DEFAULTS[provider] || '').replace(/\/+$/, '');

  if (!apiKey) {
    return res.status(200).json({ ok: false, quota: 'Belum ada API Key', detail: 'Isi api_key terlebih dahulu' });
  }

  const t0 = Date.now();
  try {
    if (provider === 'openrouter') {
      const r = await fetch('https://openrouter.ai/api/v1/auth/key', {
        headers: { Authorization: `Bearer ${apiKey}` },
      });
      const latency = Date.now() - t0;
      if (!r.ok) {
        return res.status(200).json({ ok: false, latency_ms: latency, quota: `HTTP ${r.status}`, detail: 'Key tidak valid / limit' });
      }
      const d = (await r.json())?.data || {};
      const rem = d.limit_remaining;
      const lim = d.limit;
      const usage = d.usage ?? 0;
      const quotaText = rem != null
        ? `$${Number(rem).toFixed(4)} tersisa (dari $${Number(lim).toFixed(2)})`
        : `Terpakai $${Number(usage).toFixed(4)} (Unlimited / Free Tier)`;
      return res.status(200).json({ ok: true, latency_ms: latency, quota: quotaText, detail: d.is_free_tier ? 'Free Tier' : 'Paid/Credit' });
    }

    if (provider === 'gemini') {
      const target = model || 'gemini-2.5-flash';
      const r = await fetch(`${baseUrl}/models/${encodeURIComponent(target)}?key=${encodeURIComponent(apiKey)}`);
      const latency = Date.now() - t0;
      return res.status(200).json({
        ok: r.ok,
        latency_ms: latency,
        quota: r.ok ? 'Aktif (Kuota dikelola Google AI Studio)' : `HTTP ${r.status}`,
        detail: r.ok ? `Model ${target} siap` : 'Key invalid / kuota habis',
      });
    }

    if (provider === 'anthropic') {
      const r = await fetch(`${baseUrl}/messages`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
        },
        body: JSON.stringify({ model: model || 'claude-sonnet-4-20250514', max_tokens: 1, messages: [{ role: 'user', content: 'hi' }] }),
      });
      const latency = Date.now() - t0;
      const reqRem = r.headers.get('anthropic-ratelimit-requests-remaining');
      const tokRem = r.headers.get('anthropic-ratelimit-tokens-remaining');
      const quotaText = r.ok
        ? (reqRem ? `${reqRem} req · ${tokRem || '-'} tok tersisa` : 'Aktif')
        : `HTTP ${r.status}`;
      return res.status(200).json({ ok: r.ok, latency_ms: latency, quota: quotaText, detail: 'Anthropic Rate-Limit' });
    }

    // OpenAI / Groq / DeepSeek / OpenAI-compatible
    const r = await fetch(`${baseUrl}/models`, {
      headers: { Authorization: `Bearer ${apiKey}` },
    });
    const latency = Date.now() - t0;
    const reqRem = r.headers.get('x-ratelimit-remaining-requests');
    const tokRem = r.headers.get('x-ratelimit-remaining-tokens');
    const quotaText = r.ok
      ? (reqRem || tokRem ? `${reqRem || '-'} req · ${tokRem || '-'} tok tersisa` : 'Aktif (Endpoint OK)')
      : `HTTP ${r.status}`;
    return res.status(200).json({ ok: r.ok, latency_ms: latency, quota: quotaText, detail: `${provider} live check` });
  } catch (err) {
    return res.status(200).json({
      ok: false,
      latency_ms: Date.now() - t0,
      quota: 'Gagal cek',
      detail: String(err.message || err).slice(0, 100),
    });
  }
};
