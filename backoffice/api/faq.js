// Vercel Serverless API: GET /api/faq & POST /api/faq
// Manages clickable FAQ quick-replies shown in AlergiQ ChatScreen.
const { requireAdmin } = require('./_auth');

const fs = require('fs');
const path = require('path');

const REPO = 'FikriBintangx/alergen_ver2';
const FAQ_PATH = 'backoffice/public/faq.json';

const DEFAULT_FAQ = [
  { id: 'F01', label: 'Gejala biduran & cara redakan', prompt: 'Apa saja gejala biduran (urtikaria) dan bagaimana cara meredakannya di rumah?' },
  { id: 'F02', label: 'Bahan skincare pemicu iritasi', prompt: 'Bahan skincare (INCI) apa saja yang paling sering memicu alergi atau iritasi pada kulit sensitif?' },
  { id: 'F03', label: 'Beda eksim vs dermatitis kontak', prompt: 'Apa perbedaan antara eksim (dermatitis atopik) dan dermatitis kontak alergi?' },
  { id: 'F04', label: 'Tanda bahaya alergi (IGD)', prompt: 'Apa saja tanda bahaya reaksi alergi berat (anafilaksis) yang harus segera ke IGD?' },
];

async function readFaq() {
  const ghToken = String(process.env.GITHUB_TOKEN || '').trim();
  if (ghToken) {
    try {
      const resp = await fetch(`https://api.github.com/repos/${REPO}/contents/${FAQ_PATH}?ref=main`, {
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
          if (Array.isArray(parsed)) return { items: parsed, sha: meta.sha };
        }
      }
    } catch (_) {}
  }

  try {
    const rawResp = await fetch(
      `https://raw.githubusercontent.com/${REPO}/main/${FAQ_PATH}?_cb=${Date.now()}`,
      { cache: 'no-store' }
    );
    if (rawResp.ok) {
      const parsed = await rawResp.json();
      if (Array.isArray(parsed)) return { items: parsed, sha: undefined };
    }
  } catch (_) {}

  try {
    const localFile = path.join(__dirname, '..', 'public', 'faq.json');
    if (fs.existsSync(localFile)) {
      const parsed = JSON.parse(fs.readFileSync(localFile, 'utf8'));
      if (Array.isArray(parsed)) return { items: parsed, sha: undefined };
    }
  } catch (_) {}

  return { items: DEFAULT_FAQ, sha: undefined };
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, X-Admin-Token');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
  if (req.method === 'OPTIONS') return res.status(200).end();

  if (req.method === 'GET') {
    const { items, sha } = await readFaq();
    return res.status(200).json({ ok: true, items, revision: sha || null });
  }

  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, message: 'Method not allowed' });
  }
  if (!requireAdmin(req, res)) return;

  const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  const items = Array.isArray(body.items) ? body.items : null;
  if (!items) return res.status(400).json({ ok: false, message: 'items wajib berupa array' });

  if (items.some((it) => !it || typeof it.label !== 'string' || !it.label.trim())) {
    return res.status(400).json({ ok: false, message: 'Lengkapi label setiap FAQ atau hapus baris kosong.' });
  }
  const clean = items
    .map((it, idx) => ({
      id: String(it.id || `F${String(idx + 1).padStart(2, '0')}`).trim(),
      label: String(it.label || '').trim(),
      prompt: String(it.prompt || '').trim() || it.label.trim(),
      answer: String(it.answer || '').trim(),
    }))
    .filter((it) => it.label && it.prompt);

  const ghToken = String(process.env.GITHUB_TOKEN || '').trim();
  if (!ghToken) {
    return res.status(200).json({ ok: false, message: 'GITHUB_TOKEN belum diset di Vercel.' });
  }

  try {
    const apiUrl = `https://api.github.com/repos/${REPO}/contents/${FAQ_PATH}`;
    const { sha } = await readFaq();
    if (!sha || body.revision !== sha) {
      return res.status(409).json({ ok: false, message: 'Versi FAQ belum terverifikasi atau sudah berubah. Muat ulang sebelum menyimpan.' });
    }
    const putResp = await fetch(apiUrl, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${ghToken}`,
        Accept: 'application/vnd.github+json',
        'Content-Type': 'application/json',
        'User-Agent': 'AlergiQ-Backoffice',
      },
      body: JSON.stringify({
        message: `chore(backoffice): update FAQ quick-replies (${clean.length} items)`,
        content: Buffer.from(JSON.stringify(clean, null, 2) + '\n', 'utf8').toString('base64'),
        ...(sha ? { sha } : {}),
        branch: 'main',
      }),
    });
    if (putResp.ok) {
      const saved = await putResp.json();
      return res.status(200).json({ ok: true, items: clean, revision: saved.content?.sha,
        message: 'FAQ tersimpan. Buka ulang tab chat untuk memuat perubahan.' });
    }
    const errText = await putResp.text();
    return res.status(200).json({ ok: false, message: `GitHub ${putResp.status}: ${errText.slice(0, 120)}` });
  } catch (err) {
    return res.status(200).json({ ok: false, message: String(err.message || err) });
  }
};
