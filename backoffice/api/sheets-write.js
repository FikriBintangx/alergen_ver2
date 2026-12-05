// Vercel Serverless API: POST /api/sheets-write
// Persists backoffice edits (especially 8_API_Keys) directly to GitHub repo storage
// so both Backoffice and Flutter App stay 100% synced in real time with zero manual setup.

const REPO = 'FikriBintangx/alergen_ver2';
const FILE_PATH = 'backoffice/public/api_keys.json';

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ ok: false, message: 'Method not allowed' });

  const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const tabId = String(body.tabId || '').trim();
  const rows = Array.isArray(body.rows) ? body.rows : null;
  const headers = Array.isArray(body.headers) ? body.headers : [
    'id', 'nama_config', 'provider', 'model', 'base_url', 'api_key', 'status', 'priority', 'catatan'
  ];

  if (!tabId || !rows) {
    return res.status(400).json({ ok: false, message: 'tabId dan rows wajib diisi.' });
  }

  const ghToken = String(process.env.GITHUB_TOKEN || '').trim();
  if (!ghToken) {
    return res.status(200).json({ ok: false, message: 'GITHUB_TOKEN belum diset di Vercel.' });
  }

  if (tabId !== '8_API_Keys') {
    return res.status(200).json({ ok: true, synced_to_sheets: false, message: 'Tersimpan lokal.' });
  }

  try {
    const apiUrl = `https://api.github.com/repos/${REPO}/contents/${FILE_PATH}`;
    const getResp = await fetch(apiUrl, {
      headers: {
        Authorization: `Bearer ${ghToken}`,
        Accept: 'application/vnd.github+json',
        'User-Agent': 'AlergiQ-Backoffice',
      },
    });
    let sha = undefined;
    if (getResp.ok) {
      const existing = await getResp.json();
      sha = existing.sha;
    }

    const contentStr = JSON.stringify({ headers, rows }, null, 2) + '\n';
    const putResp = await fetch(apiUrl, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${ghToken}`,
        Accept: 'application/vnd.github+json',
        'Content-Type': 'application/json',
        'User-Agent': 'AlergiQ-Backoffice',
      },
      body: JSON.stringify({
        message: `chore(backoffice): sync 8_API_Keys (${rows.length} keys)`,
        content: Buffer.from(contentStr, 'utf8').toString('base64'),
        ...(sha ? { sha } : {}),
        branch: 'main',
      }),
    });

    if (putResp.ok) {
      return res.status(200).json({ ok: true, synced_to_sheets: true, message: 'Tersinkron ke server & aplikasi!' });
    }
    const errText = await putResp.text();
    return res.status(200).json({ ok: false, message: `GitHub ${putResp.status}: ${errText.slice(0, 120)}` });
  } catch (err) {
    return res.status(200).json({ ok: false, message: String(err.message || err) });
  }
};
