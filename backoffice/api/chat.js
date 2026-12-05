// Vercel Serverless API: POST /api/chat
// Proxies AI chat from Flutter app using active config in 8_API_Keys (ALERGIQ_API_KEYS_JSON).

const DEFAULTS = {
  gemini: 'https://generativelanguage.googleapis.com/v1beta',
  openai: 'https://api.openai.com/v1',
  anthropic: 'https://api.anthropic.com/v1',
  openrouter: 'https://openrouter.ai/api/v1',
  groq: 'https://api.groq.com/openai/v1',
  deepseek: 'https://api.deepseek.com/v1',
};

function getActiveConfigs() {
  if (!process.env.ALERGIQ_API_KEYS_JSON) return [];
  try {
    const data = JSON.parse(process.env.ALERGIQ_API_KEYS_JSON);
    const headers = (data.headers || []).map((h) => String(h).toLowerCase());
    const iProv = headers.indexOf('provider');
    const iModel = headers.indexOf('model');
    const iBase = headers.indexOf('base_url');
    const iKey = headers.indexOf('api_key');
    const iStatus = headers.indexOf('status');
    const iPrio = headers.indexOf('priority');
    return (data.rows || [])
      .map((r) => ({
        provider: String(r[iProv] || '').trim().toLowerCase(),
        model: String(r[iModel] || '').trim(),
        baseUrl: String(r[iBase] || '').trim().replace(/\/+$/, ''),
        apiKey: String(r[iKey] || '').trim(),
        status: String(r[iStatus] || '').trim().toLowerCase(),
        priority: parseInt(r[iPrio] || '999', 10) || 999,
      }))
      .filter((c) => c.status === 'active' && c.apiKey)
      .sort((a, b) => a.priority - b.priority);
  } catch (_) {
    return [];
  }
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });

  const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const systemPrompt = String(body.system || '').trim();
  const userPrompt = String(body.prompt || '').trim();
  if (!userPrompt) return res.status(400).json({ ok: false, message: 'prompt wajib diisi' });

  const configs = getActiveConfigs();
  if (!configs.length) return res.status(200).json({ ok: false, message: 'Tidak ada API key Active' });

  for (const cfg of configs) {
    try {
      const base = cfg.baseUrl || DEFAULTS[cfg.provider] || '';
      if (cfg.provider === 'gemini') {
        const resp = await fetch(
          `${base}/models/${encodeURIComponent(cfg.model)}:generateContent?key=${encodeURIComponent(cfg.apiKey)}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              ...(systemPrompt ? { systemInstruction: { parts: [{ text: systemPrompt }] } } : {}),
              contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
              generationConfig: { thinkingConfig: { thinkingBudget: 0 }, maxOutputTokens: 512 },
            }),
          }
        );
        if (!resp.ok) continue;
        const data = await resp.json();
        const text = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
        if (text.trim()) return res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: cfg.model });
      } else if (cfg.provider === 'anthropic') {
        const resp = await fetch(`${base}/messages`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': cfg.apiKey,
            'anthropic-version': '2023-06-01',
          },
          body: JSON.stringify({
            model: cfg.model,
            max_tokens: 512,
            ...(systemPrompt ? { system: systemPrompt } : {}),
            messages: [{ role: 'user', content: userPrompt }],
          }),
        });
        if (!resp.ok) continue;
        const data = await resp.json();
        const text = data?.content?.[0]?.text || '';
        if (text.trim()) return res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: cfg.model });
      } else {
        const resp = await fetch(`${base}/chat/completions`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${cfg.apiKey}`,
          },
          body: JSON.stringify({
            model: cfg.model,
            messages: [
              ...(systemPrompt ? [{ role: 'system', content: systemPrompt }] : []),
              { role: 'user', content: userPrompt },
            ],
          }),
        });
        if (!resp.ok) continue;
        const data = await resp.json();
        const text = data?.choices?.[0]?.message?.content || '';
        if (text.trim()) return res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: cfg.model });
      }
    } catch (_) {}
  }

  return res.status(200).json({ ok: false, message: 'Semua provider Active gagal merespons' });
};
