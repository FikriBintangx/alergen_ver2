// Vercel Serverless API: POST /api/chat & GET /api/chat (logs)
// Proxies AI chat from Flutter app using live active config in backoffice/public/api_keys.json.

const fs = require('fs');
const path = require('path');

const REPO = 'FikriBintangx/alergen_ver2';
const KEYS_PATH = 'backoffice/public/api_keys.json';
const LOGS_PATH = 'backoffice/public/chat_logs.json';

const DEFAULTS = {
  gemini: 'https://generativelanguage.googleapis.com/v1beta',
  openai: 'https://api.openai.com/v1',
  anthropic: 'https://api.anthropic.com/v1',
  openrouter: 'https://openrouter.ai/api/v1',
  groq: 'https://api.groq.com/openai/v1',
  deepseek: 'https://api.deepseek.com/v1',
};

// In-memory ring buffer fallback when GITHUB_TOKEN is not set
const memoryLogs = [];

function parseActiveConfigs(data) {
  if (!data || !Array.isArray(data.headers) || !Array.isArray(data.rows)) return [];
  const headers = data.headers.map((h) => String(h).toLowerCase());
  const iProv = headers.indexOf('provider');
  const iModel = headers.indexOf('model');
  const iBase = headers.indexOf('base_url');
  const iKey = headers.indexOf('api_key');
  const iStatus = headers.indexOf('status');
  const iPrio = headers.indexOf('priority');
  return data.rows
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
}

async function getActiveConfigs() {
  const ghToken = String(process.env.GITHUB_TOKEN || '').trim();
  if (ghToken) {
    try {
      const resp = await fetch(`https://api.github.com/repos/${REPO}/contents/${KEYS_PATH}`, {
        cache: 'no-store',
        headers: {
          Authorization: `Bearer ${ghToken}`,
          Accept: 'application/vnd.github+json',
          'User-Agent': 'AlergiQ-Backoffice',
        },
      });
      if (resp.ok) {
        const meta = await resp.json();
        if (meta && meta.content) {
          const data = JSON.parse(Buffer.from(meta.content, 'base64').toString('utf8'));
          const hasAnyKey = (data?.rows || []).some((r) => String(r[5] || '').trim() !== '');
          if (hasAnyKey) return parseActiveConfigs(data);
        }
      }
    } catch (_) {}
  }

  try {
    const rawResp = await fetch(
      `https://raw.githubusercontent.com/${REPO}/main/${KEYS_PATH}?_cb=${Date.now()}`,
      { cache: 'no-store' }
    );
    if (rawResp.ok) {
      const data = await rawResp.json();
      const parsed = parseActiveConfigs(data);
      if (parsed.length) return parsed;
    }
  } catch (_) {}

  try {
    const localFile = path.join(__dirname, '..', 'public', 'api_keys.json');
    if (fs.existsSync(localFile)) {
      const data = JSON.parse(fs.readFileSync(localFile, 'utf8'));
      const parsed = parseActiveConfigs(data);
      if (parsed.length) return parsed;
    }
  } catch (_) {}

  if (process.env.ALERGIQ_API_KEYS_JSON) {
    try {
      const parsed = parseActiveConfigs(JSON.parse(process.env.ALERGIQ_API_KEYS_JSON));
      if (parsed.length) return parsed;
    } catch (_) {}
  }

  try {
    const sheetsResp = await fetch(
      `https://alergiq-backoffice.vercel.app/api/sheets-live?_cb=${Date.now()}`,
      { cache: 'no-store' }
    );
    if (sheetsResp.ok) {
      const sheetsData = await sheetsResp.json();
      const parsed = parseActiveConfigs(sheetsData?.sheets?.['8_API_Keys']);
      if (parsed.length) return parsed;
    }
  } catch (_) {}

  return [];
}

async function readLogsFromGitHub() {
  const ghToken = String(process.env.GITHUB_TOKEN || '').trim();
  if (ghToken) {
    try {
      const resp = await fetch(`https://api.github.com/repos/${REPO}/contents/${LOGS_PATH}`, {
        cache: 'no-store',
        headers: {
          Authorization: `Bearer ${ghToken}`,
          Accept: 'application/vnd.github+json',
          'User-Agent': 'AlergiQ-Backoffice',
        },
      });
      if (resp.ok) {
        const meta = await resp.json();
        if (meta && meta.content) {
          const parsed = JSON.parse(Buffer.from(meta.content, 'base64').toString('utf8'));
          return { logs: Array.isArray(parsed) ? parsed : [], sha: meta.sha };
        }
      }
    } catch (_) {}
  }
  try {
    const rawResp = await fetch(
      `https://raw.githubusercontent.com/${REPO}/main/${LOGS_PATH}?_cb=${Date.now()}`,
      { cache: 'no-store' }
    );
    if (rawResp.ok) {
      const parsed = await rawResp.json();
      return { logs: Array.isArray(parsed) ? parsed : [], sha: undefined };
    }
  } catch (_) {}
  return { logs: [...memoryLogs], sha: undefined };
}

async function appendChatLog(entry) {
  memoryLogs.unshift(entry);
  if (memoryLogs.length > 100) memoryLogs.length = 100;

  const ghToken = String(process.env.GITHUB_TOKEN || '').trim();
  if (!ghToken) return;

  try {
    const apiUrl = `https://api.github.com/repos/${REPO}/contents/${LOGS_PATH}`;
    const { logs, sha } = await readLogsFromGitHub();
    const updated = [entry, ...logs].slice(0, 100);
    await fetch(apiUrl, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${ghToken}`,
        Accept: 'application/vnd.github+json',
        'Content-Type': 'application/json',
        'User-Agent': 'AlergiQ-Backoffice',
      },
      body: JSON.stringify({
        message: `chore(logs): ${entry.status} ${entry.provider || '-'}`,
        content: Buffer.from(JSON.stringify(updated, null, 2) + '\n', 'utf8').toString('base64'),
        ...(sha ? { sha } : {}),
        branch: 'main',
      }),
    });
  } catch (_) {}
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
  if (req.method === 'OPTIONS') return res.status(200).end();

  if (req.method === 'GET') {
    const { logs } = await readLogsFromGitHub();
    return res.status(200).json({ ok: true, logs });
  }

  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });

  const startedAt = Date.now();
  const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const SCOPE_GUARD =
    'BATASAN MUTLAK: Kamu HANYA boleh menjawab pertanyaan seputar alergi, kesehatan kulit, makanan pemicu alergi, bahan skincare (INCI), dan edukasi medis terkait. Jika pertanyaan di luar topik tersebut (seperti koding, matematika, politik, hiburan, sejarah, atau topik umum lainnya), WAJIB jawab PERSIS hanya dengan kalimat: "Maaf itu bukan ranah saya" tanpa tambahan kata atau simbol apa pun.';
  const rawSystem = String(body.system || '').trim();
  const systemPrompt = rawSystem ? `${rawSystem}\n\n${SCOPE_GUARD}` : SCOPE_GUARD;
  const userPrompt = String(body.prompt || '').trim();
  const imageBase64 = String(body.imageBase64 || '').trim();
  const imageMimeType = String(body.imageMimeType || 'image/jpeg').trim();
  if (!userPrompt && !imageBase64) return res.status(400).json({ ok: false, message: 'prompt atau gambar wajib diisi' });

  const configs = await getActiveConfigs();
  if (!configs.length) {
    await appendChatLog({
      ts: new Date().toISOString(),
      status: 'FAIL',
      provider: '-',
      model: '-',
      latencyMs: Date.now() - startedAt,
      prompt: userPrompt.slice(0, 200),
      error: 'Tidak ada API key Active',
    });
    return res.status(200).json({ ok: false, message: 'Tidak ada API key Active' });
  }

  const errors = [];
  for (const cfg of configs) {
    try {
      const base = cfg.baseUrl || DEFAULTS[cfg.provider] || '';
      if (cfg.provider === 'gemini') {
        const modelsToTry = [cfg.model];
        if (cfg.model !== 'gemini-3.5-flash-lite') modelsToTry.push('gemini-3.5-flash-lite');
        for (const m of modelsToTry) {
          const userParts = [];
          if (imageBase64) {
            userParts.push({ inlineData: { mimeType: imageMimeType, data: imageBase64 } });
          }
          userParts.push({ text: userPrompt || 'Analisis foto kulit/produk ini terkait alergi atau skincare INCI.' });
          const resp = await fetch(
            `${base}/models/${encodeURIComponent(m)}:generateContent?key=${encodeURIComponent(cfg.apiKey)}`,
            {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({
                ...(systemPrompt ? { systemInstruction: { parts: [{ text: systemPrompt }] } } : {}),
                contents: [{ role: 'user', parts: userParts }],
                generationConfig: {
                  maxOutputTokens: 1500,
                  thinkingConfig: { thinkingBudget: 0 },
                },
              }),
            }
          );
          if (!resp.ok) {
            errors.push(`${cfg.provider}/${m}: HTTP ${resp.status}`);
            continue;
          }
          const data = await resp.json();
          const text = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
          if (text.trim()) {
            await appendChatLog({
              ts: new Date().toISOString(),
              status: 'OK',
              provider: cfg.provider,
              model: m,
              latencyMs: Date.now() - startedAt,
              prompt: userPrompt.slice(0, 200),
              reply: text.trim().slice(0, 200),
            });
            return res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: m });
          }
        }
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
            max_tokens: 1500,
            ...(systemPrompt ? { system: systemPrompt } : {}),
            messages: [{ role: 'user', content: userPrompt }],
          }),
        });
        if (!resp.ok) {
          errors.push(`${cfg.provider}/${cfg.model}: HTTP ${resp.status}`);
          continue;
        }
        const data = await resp.json();
        const text = data?.content?.[0]?.text || '';
        if (text.trim()) {
          await appendChatLog({
            ts: new Date().toISOString(),
            status: 'OK',
            provider: cfg.provider,
            model: cfg.model,
            latencyMs: Date.now() - startedAt,
            prompt: userPrompt.slice(0, 200),
            reply: text.trim().slice(0, 200),
          });
          return res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: cfg.model });
        }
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
        if (!resp.ok) {
          errors.push(`${cfg.provider}/${cfg.model}: HTTP ${resp.status}`);
          continue;
        }
        const data = await resp.json();
        const text = data?.choices?.[0]?.message?.content || '';
        if (text.trim()) {
          await appendChatLog({
            ts: new Date().toISOString(),
            status: 'OK',
            provider: cfg.provider,
            model: cfg.model,
            latencyMs: Date.now() - startedAt,
            prompt: userPrompt.slice(0, 200),
            reply: text.trim().slice(0, 200),
          });
          return res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: cfg.model });
        }
      }
    } catch (err) {
      errors.push(`${cfg.provider}/${cfg.model}: ${String(err.message || err)}`);
    }
  }

  await appendChatLog({
    ts: new Date().toISOString(),
    status: 'FAIL',
    provider: configs.map((c) => c.provider).join(','),
    model: configs.map((c) => c.model).join(','),
    latencyMs: Date.now() - startedAt,
    prompt: userPrompt.slice(0, 200),
    error: errors.join(' | ') || 'Semua provider Active gagal merespons',
  });
  return res.status(200).json({ ok: false, message: 'Semua provider Active gagal merespons' });
};
