// Shared (server-only): AlergiQ API key bank.
// Source of truth: private Vercel Edge Config item "api_keys" ({ headers, rows }).
// Optional bootstrap: env ALERGIQ_API_KEYS_JSON (same shape), merged after the bank.
// Files prefixed with "_" are not exposed as Vercel routes.

const KEY_HEADERS = ['id', 'nama_config', 'provider', 'model', 'base_url', 'api_key', 'status', 'priority', 'catatan'];
const KEY_COL = 5;
const BANK_ITEM = 'api_keys';
const TEAM_ID = process.env.VERCEL_TEAM_ID || 'team_TcjGEU5WAksi5IbearWjdkV8';

const DEFAULTS = {
  gemini: 'https://generativelanguage.googleapis.com/v1beta',
  openai: 'https://api.openai.com/v1',
  anthropic: 'https://api.anthropic.com/v1',
  openrouter: 'https://openrouter.ai/api/v1',
  groq: 'https://api.groq.com/openai/v1',
  deepseek: 'https://api.deepseek.com/v1',
};

function edgeConfigParts() {
  const raw = String(process.env.EDGE_CONFIG || '').trim();
  if (!raw) return null;
  try {
    const u = new URL(raw);
    const id = u.pathname.replace(/^\/+/, '').split('/')[0];
    const token = u.searchParams.get('token');
    return id && token ? { id, token } : null;
  } catch (_) {
    return null;
  }
}

function normalizeBank(data) {
  const rows = Array.isArray(data?.rows) ? data.rows : [];
  return {
    headers: KEY_HEADERS,
    rows: rows.map((r) => KEY_HEADERS.map((_, i) => String((Array.isArray(r) ? r[i] : '') ?? '').trim())),
  };
}

async function readKeyBank() {
  const ec = edgeConfigParts();
  if (!ec) return normalizeBank(null);
  const resp = await fetch(
    `https://edge-config.vercel.com/${ec.id}/item/${BANK_ITEM}?token=${encodeURIComponent(ec.token)}`,
    { cache: 'no-store' }
  );
  if (resp.status === 404) return normalizeBank(null);
  if (!resp.ok) throw new Error(`Edge Config read HTTP ${resp.status}`);
  return normalizeBank(await resp.json());
}

async function writeKeyBank(bank) {
  const ec = edgeConfigParts();
  const apiToken = String(process.env.VERCEL_API_TOKEN || '').trim();
  if (!ec) throw new Error('EDGE_CONFIG belum diset di Vercel.');
  if (!apiToken) throw new Error('VERCEL_API_TOKEN belum diset di Vercel.');
  const resp = await fetch(
    `https://api.vercel.com/v1/edge-config/${ec.id}/items?teamId=${encodeURIComponent(TEAM_ID)}`,
    {
      method: 'PATCH',
      headers: { Authorization: `Bearer ${apiToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ items: [{ operation: 'upsert', key: BANK_ITEM, value: normalizeBank(bank) }] }),
    }
  );
  if (!resp.ok) {
    const t = await resp.text().catch(() => '');
    throw new Error(`Edge Config write HTTP ${resp.status}: ${t.slice(0, 160)}`);
  }
}

function maskKey(key) {
  const k = String(key || '');
  if (!k) return '';
  return `••••${k.slice(-4)}`;
}

function isMasked(v) {
  return String(v || '').startsWith('••••');
}

// Public/admin views never contain the raw key.
function maskBank(bank) {
  const b = normalizeBank(bank);
  return { headers: b.headers, rows: b.rows.map((r) => r.map((c, i) => (i === KEY_COL ? maskKey(c) : c))) };
}

function findStoredKey(bank, id) {
  const row = normalizeBank(bank).rows.find((r) => r[0] === String(id || ''));
  return row ? row[KEY_COL] : '';
}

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
    .filter((c) => c.status === 'active' && c.apiKey && !isMasked(c.apiKey))
    .sort((a, b) => a.priority - b.priority);
}

async function getActiveConfigs() {
  let configs = [];
  try {
    configs = parseActiveConfigs(await readKeyBank());
  } catch (_) {}
  if (process.env.ALERGIQ_API_KEYS_JSON) {
    try {
      const envConfigs = parseActiveConfigs(JSON.parse(process.env.ALERGIQ_API_KEYS_JSON));
      // Bank first; env entries act as a backup pool.
      configs = [...configs, ...envConfigs.map((c) => ({ ...c, priority: c.priority + 1000 }))];
    } catch (_) {}
  }
  return configs;
}

module.exports = {
  DEFAULTS,
  KEY_HEADERS,
  KEY_COL,
  readKeyBank,
  writeKeyBank,
  maskBank,
  isMasked,
  findStoredKey,
  getActiveConfigs,
  parseActiveConfigs,
};
