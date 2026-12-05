// Vercel Serverless API: GET /api/sheets-live
// Pulls live real-time data from all 7 tabs of the AlergiQ Google Sheet (no caching).
const SPREADSHEET_ID =
  process.env.ALERG_SHEET_ID || '1N23TQyJFGvwqf0WLE_Nwf0Xw2KGg9F9lveWksO1vGo4';

const TABS = [
  { id: '1_Penyakit_Kulit_Alergi', label: 'Penyakit Kulit & Alergi' },
  { id: '2_Indikator_Gejala', label: 'Indikator Gejala' },
  { id: '3_Makanan_Pemicu', label: 'Makanan Pemicu' },
  { id: '4_Skincare_INCI', label: 'Skincare INCI' },
  { id: '5_Rules_Forward_Chaining', label: 'Rules Forward Chaining' },
  { id: '6_Red_Flags_Darurat', label: 'Red Flags Darurat' },
  { id: '7_Visual_Patterns', label: 'Visual Patterns' },
  { id: '8_API_Keys', label: 'API Keys & Models', optional: true },
];

const API_KEYS_FALLBACK = {
  headers: ['id', 'nama_config', 'provider', 'model', 'base_url', 'api_key', 'status', 'priority', 'catatan'],
  rows: [
    ['K01', 'Gemini Default', 'gemini', 'gemini-2.5-flash', 'https://generativelanguage.googleapis.com/v1beta', '', 'Standby', '1', 'Isi API key Google AI Studio di Google Sheets'],
    ['K02', 'OpenAI Chat', 'openai', 'gpt-4o-mini', 'https://api.openai.com/v1', '', 'Standby', '2', 'Support GPT-4o / GPT-4.1 / o-series'],
    ['K03', 'Anthropic Claude', 'anthropic', 'claude-sonnet-4-20250514', 'https://api.anthropic.com/v1', '', 'Standby', '3', 'Support Claude 3.7 / 4 Sonnet & Haiku'],
    ['K04', 'OpenRouter Universal', 'openrouter', 'anthropic/claude-3.5-sonnet', 'https://openrouter.ai/api/v1', '', 'Standby', '4', '1 key untuk semua model (Llama/DeepSeek/Qwen/Claude)'],
  ],
};

function parseCsvRows(text) {
  const rows = [];
  let row = [];
  let cell = '';
  let inQuotes = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === '"' && text[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (ch === '"') {
        inQuotes = false;
      } else {
        cell += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === ',') {
      row.push(cell);
      cell = '';
    } else if (ch === '\n') {
      row.push(cell.replace(/\r$/, ''));
      if (row.some((v) => v.trim() !== '')) rows.push(row);
      row = [];
      cell = '';
    } else {
      cell += ch;
    }
  }
  if (cell.length || row.length) {
    row.push(cell.replace(/\r$/, ''));
    if (row.some((v) => v.trim() !== '')) rows.push(row);
  }
  if (!rows.length) return { headers: [], rows: [] };
  const rawHeaders = rows[0].map((h) => h.trim());
  while (rawHeaders.length && !rawHeaders[rawHeaders.length - 1]) {
    rawHeaders.pop();
  }
  const headers = rawHeaders;
  const dataRows = rows.slice(1).map((r) =>
    headers.map((_, idx) => (r[idx] ?? '').trim())
  );
  return { headers, rows: dataRows };
}

async function fetchLiveApiKeysFromRepo() {
  if (process.env.ALERGIQ_API_KEYS_JSON) {
    try {
      const envData = JSON.parse(process.env.ALERGIQ_API_KEYS_JSON);
      if (envData && Array.isArray(envData.headers) && Array.isArray(envData.rows)) return envData;
    } catch (_) {}
  }
  const ghToken = String(process.env.GITHUB_TOKEN || '').trim();
  if (ghToken) {
    const apiUrl = 'https://api.github.com/repos/FikriBintangx/alergen_ver2/contents/backoffice/public/api_keys.json';
    const resp = await fetch(apiUrl, {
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
        if (data && Array.isArray(data.headers) && Array.isArray(data.rows)) return data;
      }
    }
  }
  const url = `https://raw.githubusercontent.com/FikriBintangx/alergen_ver2/main/backoffice/public/api_keys.json?_cb=${Date.now()}`;
  const resp = await fetch(url, { cache: 'no-store' });
  if (!resp.ok) return null;
  const data = await resp.json();
  if (data && Array.isArray(data.headers) && Array.isArray(data.rows)) return data;
  return null;
}

async function fetchLiveTab(tabId) {
  const url = `https://docs.google.com/spreadsheets/d/${SPREADSHEET_ID}/gviz/tq?tqx=out:csv&sheet=${encodeURIComponent(tabId)}&_cb=${Date.now()}`;
  const resp = await fetch(url, { cache: 'no-store' });
  if (!resp.ok) {
    throw new Error(`Sheet ${tabId} HTTP ${resp.status}`);
  }
  const csv = await resp.text();
  return parseCsvRows(csv);
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
  res.setHeader('Pragma', 'no-cache');
  if (req.method === 'OPTIONS') return res.status(200).end();

  try {
    const settled = await Promise.all(
      TABS.map(async (t) => {
        try {
          const data = await fetchLiveTab(t.id);
          if (t.id === '8_API_Keys') {
            const hasSheetsKeys = data.headers && data.headers.includes('api_key') && (data.rows || []).some(r => String(r[5] || '').trim() !== '');
            if (hasSheetsKeys) return [t.id, data];
            const repoKeys = await fetchLiveApiKeysFromRepo();
            if (repoKeys && (repoKeys.rows || []).some(r => String(r[5] || '').trim() !== '')) {
              return [t.id, repoKeys];
            }
            if (data.headers && data.headers.includes('api_key')) return [t.id, data];
            return [t.id, repoKeys || API_KEYS_FALLBACK];
          }
          return [t.id, data];
        } catch (tabErr) {
          if (t.optional && t.id === '8_API_Keys') {
            return [t.id, API_KEYS_FALLBACK];
          }
          throw tabErr;
        }
      })
    );
    const sheets = Object.fromEntries(settled);
    const counts = {};
    for (const t of TABS) {
      counts[t.id] = (sheets[t.id]?.rows || []).length;
    }
    return res.status(200).json({
      meta: {
        source: 'google_sheets_live',
        spreadsheet_id: SPREADSHEET_ID,
        spreadsheet_url: `https://docs.google.com/spreadsheets/d/${SPREADSHEET_ID}`,
        synced_at: new Date().toISOString(),
        tabs: TABS,
        counts,
      },
      sheets,
    });
  } catch (err) {
    return res.status(502).json({
      error: 'Gagal sync live dari Google Sheets.',
      detail: String(err),
    });
  }
};
