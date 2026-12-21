// Vercel Serverless API: GET /api/dataset (backoffice)
// Consumed by the Flutter app (AllergenData background refresh).
// Tarik live 6 tab dari Google Sheet AlergiQ Master Dataset -> JSON
const SPREADSHEET_ID =
  process.env.ALERG_SHEET_ID || '1N23TQyJFGvwqf0WLE_Nwf0Xw2KGg9F9lveWksO1vGo4';

const { SHEETS } = require('./_dataset');

function parseCsv(text) {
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
  if (rows.length < 2) return [];
  const headers = rows[0].map((h) => h.trim());
  return rows.slice(1).map((r) => {
    const obj = {};
    headers.forEach((h, idx) => {
      obj[h] = (r[idx] ?? '').trim();
    });
    return obj;
  });
}

// Columns the app reads as numbers (Dart casts them with `as num`).
const NUMERIC_FIELDS = new Set(['bobot_cf', 'skor_risiko', 'cf_pakar']);

function normalizeRows(rows) {
  return rows.map((row) => {
    const out = {};
    for (const [k, v] of Object.entries(row)) {
      if (!k) continue; // drop unnamed helper columns
      if (NUMERIC_FIELDS.has(k)) {
        const num = Number(String(v).replace(',', '.'));
        out[k] = Number.isFinite(num) && String(v).trim() !== '' ? num : null;
      } else {
        out[k] = v;
      }
    }
    return out;
  });
}

async function fetchSheet(sheetName) {
  const url = `https://docs.google.com/spreadsheets/d/${SPREADSHEET_ID}/gviz/tq?tqx=out:csv&sheet=${encodeURIComponent(sheetName)}`;
  const resp = await fetch(url, { cache: 'no-store', signal: AbortSignal.timeout(8000) });
  if (!resp.ok) throw new Error(`Failed to fetch ${sheetName}: ${resp.status}`);
  const csv = await resp.text();
  return normalizeRows(parseCsv(csv));
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Cache-Control', 'no-store');
  if (req.method === 'OPTIONS') return res.status(200).end();

  try {
    const entries = await Promise.all(
      Object.entries(SHEETS).map(async ([key, sheetName]) => [
        key,
        await fetchSheet(sheetName).catch((error) => {
          if (key === 'visual_patterns') return [];
          throw error;
        }),
      ])
    );
    const payload = Object.fromEntries(entries);
    if (entries.some(([key, rows]) => key !== 'visual_patterns' && !rows.length)) {
      throw new Error('Dataset tidak lengkap');
    }
    payload.metadata = {
      source: 'google_sheets_live',
      spreadsheet_id: SPREADSHEET_ID,
      synced_at: new Date().toISOString(),
    };
    return res.status(200).json(payload);
  } catch (err) {
    return res.status(502).json({
      error: 'Gagal menarik data dari Google Sheets (pastikan akses sheet: Anyone with the link - Viewer).',
    });
  }
};
