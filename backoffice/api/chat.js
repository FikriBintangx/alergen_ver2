// Vercel Serverless API: POST /api/chat & GET /api/chat (logs)
// Proxies AI chat from the Flutter app & web using the Active configs of the backoffice API key bank.

const { DEFAULTS, getActiveConfigs } = require('./_keys');
const { requireAdmin } = require('./_auth');

const REPO = 'FikriBintangx/alergen_ver2';
const LOGS_PATH = 'backoffice/public/chat_logs.json';

// Per-attempt timeout so one slow/overloaded model cannot stall the whole request.
const ATTEMPT_TIMEOUT_MS = Number(process.env.AI_ATTEMPT_TIMEOUT_MS || 20000);
// Extra Gemini models tried after the configured one (comma separated, must be valid model ids).
// Optional pin via env; otherwise discovered from the Gemini models list for the key (cached).
const GEMINI_FALLBACK_MODELS = String(process.env.GEMINI_FALLBACK_MODELS || '')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);
const MAX_GEMINI_ATTEMPTS = 4;
const discoveredModels = new Map(); // apiKey -> { at, models }

async function discoverGeminiModels(base, apiKey, requestDeadline) {
  const hit = discoveredModels.get(apiKey);
  if (hit && Date.now() - hit.at < 10 * 60 * 1000) return hit.models;
  let models = [];
  try {
    const resp = await fetchWithTimeout(`${base}/models?pageSize=200&key=${encodeURIComponent(apiKey)}`, {}, 5000, requestDeadline);
    if (resp.ok) {
      const data = await resp.json();
      models = (data.models || [])
        .filter((m) => (m.supportedGenerationMethods || []).includes('generateContent'))
        .map((m) => String(m.name || '').replace(/^models\//, ''))
        .filter((id) => /flash/.test(id) && !/(image|tts|audio|live|embedding|exp|preview)/.test(id))
        // newest first, "-lite" after its full sibling
        .sort((a, b) => {
          const base = (id) => id.replace(/-lite.*$/, '');
          return base(b).localeCompare(base(a), undefined, { numeric: true }) || a.length - b.length;
        });
    }
  } catch (_) {}
  discoveredModels.set(apiKey, { at: Date.now(), models });
  return models;
}

// In-memory ring buffer fallback when GITHUB_TOKEN is not set
const memoryLogs = [];

// Whole-request budget: stays under the app's 50s client timeout.
const REQUEST_BUDGET_MS = Number(process.env.AI_REQUEST_BUDGET_MS || 45000);
async function fetchWithTimeout(url, opts, ms = ATTEMPT_TIMEOUT_MS, requestDeadline = 0) {
  if (requestDeadline) ms = Math.max(1000, Math.min(ms, requestDeadline - Date.now()));
  const controller = new AbortController();
  const t = setTimeout(() => controller.abort(), ms);
  try {
    return await fetch(url, { ...opts, signal: controller.signal });
  } finally {
    clearTimeout(t);
  }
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
    if (!requireAdmin(req, res)) return;
    const { logs } = await readLogsFromGitHub();
    return res.status(200).json({ ok: true, logs });
  }

  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });

  const startedAt = Date.now();
  const requestDeadline = startedAt + REQUEST_BUDGET_MS;
  let body;
  try {
    body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  } catch (_) {
    return res.status(400).json({ ok: false, message: 'Body JSON tidak valid' });
  }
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
    res.status(200).json({ ok: false, message: 'Tidak ada API key Active' });
    await appendChatLog({
      ts: new Date().toISOString(),
      status: 'FAIL',
      provider: '-',
      model: '-',
      latencyMs: Date.now() - startedAt,
      prompt: userPrompt.slice(0, 200),
      error: 'Tidak ada API key Active',
    });
    return;
  }

  const errors = [];
  for (const cfg of configs) {
    if (Date.now() > requestDeadline - 1500) break;
    try {
      const base = cfg.baseUrl || DEFAULTS[cfg.provider] || '';
      if (cfg.provider === 'gemini') {
        const discovered = await discoverGeminiModels(base, cfg.apiKey, requestDeadline);
        const modelsToTry = [...new Set([cfg.model, ...GEMINI_FALLBACK_MODELS, ...discovered])].slice(0, MAX_GEMINI_ATTEMPTS);
        for (const m of modelsToTry) {
          if (Date.now() > requestDeadline - 1500) break;
          const userParts = [];
          if (imageBase64) {
            userParts.push({ inlineData: { mimeType: imageMimeType, data: imageBase64 } });
          }
          userParts.push({ text: userPrompt || 'Analisis foto kulit/produk ini terkait alergi atau skincare INCI.' });
          let resp;
          try {
            resp = await fetchWithTimeout(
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
            },
            ATTEMPT_TIMEOUT_MS,
            requestDeadline
          );
          } catch (err) {
            errors.push(`${cfg.provider}/${m}: ${err.name === 'AbortError' ? 'timeout' : String(err.message || err)}`);
            continue;
          }
          if (!resp.ok) {
            errors.push(`${cfg.provider}/${m}: HTTP ${resp.status}`);
            continue;
          }
          const data = await resp.json();
          const text = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
          if (text.trim()) {
            res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: m });
            await appendChatLog({
              ts: new Date().toISOString(),
              status: 'OK',
              provider: cfg.provider,
              model: m,
              latencyMs: Date.now() - startedAt,
              prompt: userPrompt.slice(0, 200),
              reply: text.trim().slice(0, 200),
            });
            return;
          }
        }
      } else if (cfg.provider === 'anthropic') {
        const resp = await fetchWithTimeout(`${base}/messages`, {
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
        }, ATTEMPT_TIMEOUT_MS, requestDeadline);
        if (!resp.ok) {
          errors.push(`${cfg.provider}/${cfg.model}: HTTP ${resp.status}`);
          continue;
        }
        const data = await resp.json();
        const text = data?.content?.[0]?.text || '';
        if (text.trim()) {
          res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: cfg.model });
          await appendChatLog({
            ts: new Date().toISOString(),
            status: 'OK',
            provider: cfg.provider,
            model: cfg.model,
            latencyMs: Date.now() - startedAt,
            prompt: userPrompt.slice(0, 200),
            reply: text.trim().slice(0, 200),
          });
          return;
        }
      } else {
        const resp = await fetchWithTimeout(`${base}/chat/completions`, {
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
        }, ATTEMPT_TIMEOUT_MS, requestDeadline);
        if (!resp.ok) {
          errors.push(`${cfg.provider}/${cfg.model}: HTTP ${resp.status}`);
          continue;
        }
        const data = await resp.json();
        const text = data?.choices?.[0]?.message?.content || '';
        if (text.trim()) {
          res.status(200).json({ ok: true, answer: text.trim(), provider: cfg.provider, model: cfg.model });
          await appendChatLog({
            ts: new Date().toISOString(),
            status: 'OK',
            provider: cfg.provider,
            model: cfg.model,
            latencyMs: Date.now() - startedAt,
            prompt: userPrompt.slice(0, 200),
            reply: text.trim().slice(0, 200),
          });
          return;
        }
      }
    } catch (err) {
      errors.push(`${cfg.provider}/${cfg.model}: ${String(err.message || err)}`);
    }
  }

  res.status(200).json({ ok: false, message: 'Semua provider Active gagal merespons' });
  await appendChatLog({
    ts: new Date().toISOString(),
    status: 'FAIL',
    provider: configs.map((c) => c.provider).join(','),
    model: configs.map((c) => c.model).join(','),
    latencyMs: Date.now() - startedAt,
    prompt: userPrompt.slice(0, 200),
    error: errors.join(' | ') || 'Semua provider Active gagal merespons',
  });
};
