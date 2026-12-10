// Vercel Serverless API: POST /api/key-quota
// Checks remaining quota / credits / rate-limit headers for a given provider API key.

const { DEFAULTS, readKeyBank, findStoredKey, isMasked } = require('./_keys');
const { requireAdmin } = require('./_auth');

module.exports = async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });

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
      // Real 1-token generate: model metadata GET does not reflect rate limits / quota.
      const r = await fetch(`${baseUrl}/models/${encodeURIComponent(target)}:generateContent?key=${encodeURIComponent(apiKey)}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          contents: [{ role: 'user', parts: [{ text: 'ping' }] }],
          generationConfig: { maxOutputTokens: 1 },
        }),
      });
      const latency = Date.now() - t0;
      const statusText = {
        400: 'Request ditolak (model tidak mendukung / parameter)',
        403: 'Key tidak punya akses',
        404: `Model ${target} tidak tersedia untuk key ini`,
        429: 'Kuota / rate limit habis (HTTP 429)',
        503: 'Model sedang overload (HTTP 503)',
      }[r.status];
      return res.status(200).json({
        ok: r.ok,
        latency_ms: latency,
        quota: r.ok ? 'Aktif — generate berhasil' : statusText || `HTTP ${r.status}`,
        detail: r.ok ? `Model ${target} siap dipakai` : statusText || 'Key invalid / kuota habis',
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
