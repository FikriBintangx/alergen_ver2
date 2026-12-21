// Only edited cells are written. Never accept a spreadsheet URL or credentials from the browser.
const { sign } = require('node:crypto');
const { SHEETS } = require('./_dataset');
const endpoint = 'https://oauth2.googleapis.com/token';

async function accessToken(credentials) {
  const encode = (obj) => Buffer.from(JSON.stringify(obj)).toString('base64url');
  const iat = Math.floor(Date.now() / 1000);
  const claims = {
    iss: credentials.client_email, scope: 'https://www.googleapis.com/auth/spreadsheets',
    aud: endpoint, iat, exp: iat + 600,
  };
  const data = encode({ alg: 'RS256', typ: 'JWT' }) + '.' + encode(claims);
  const signature = sign('RSA-SHA256', Buffer.from(data), credentials.private_key);
  const response = await fetch(endpoint, {
    method: 'POST', signal: AbortSignal.timeout(6000),
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: data + '.' + signature.toString('base64url'),
    }),
  });
  if (!response.ok) throw new Error();
  const token = (await response.json()).access_token;
  if (!token) throw new Error();
  return token;
}

function column(n) {
  let name = '';
  while (n > 0) {
    n--;
    name = String.fromCharCode(65 + n % 26) + name;
    n = Math.floor(n / 26);
  }
  return name;
}

async function writeDatasetRow({ tabId, headers, previous, row }, res) {
  const fail = (code, message) => res.status(code).json({ ok: false, synced_to_sheets: false, message });
  const valid = (a) => Array.isArray(a) && a.every((v) => typeof v === 'string');
  if (!Object.values(SHEETS).includes(tabId) || !valid(headers) || !headers.length ||
      !valid(row) || row.length !== headers.length || !row[0].trim() ||
      (previous !== null && (!valid(previous) || previous.length !== headers.length || !previous[0].trim()))) {
    return fail(400, 'Kirim satu baris lengkap dengan ID dan versi awalnya.');
  }
  const { ALERG_SHEET_ID: id, GOOGLE_SERVICE_ACCOUNT_JSON: json } = process.env;
  if (!id || !json) return fail(503, 'Belum tersimpan. Akses tulis Google Sheets belum dikonfigurasi di server.');
  try {
    const token = await accessToken(JSON.parse(json));
    const base = 'https://sheets.googleapis.com/v4/spreadsheets/' + encodeURIComponent(id) + '/values';
    async function sheets(path, body) {
      const resp = await fetch(base + path, {
        method: body ? 'POST' : 'GET', cache: 'no-store', signal: AbortSignal.timeout(8000),
        headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
        body: body && JSON.stringify(body),
      });
      if (!resp.ok) throw new Error();
      return resp.json();
    }
    const range = "'" + tabId + "'!";
    const path = '/' + encodeURIComponent(range + 'A1:' + column(headers.length));
    const { values } = await sheets(path);
    const norm = (v) => String(v ?? '').trim().replace(/\r\n/g, '\n');
    const same = (a, b) => a.every((v, i) => norm(v) === norm(b[i]));
    const conflict = () => fail(409, 'Data di Sheets sudah berubah. Sinkronkan ulang sebelum mengedit.');
    if (!values?.length || !same(headers, values[0])) return conflict();
    const rows = values.slice(1);
    const matches = rows.map((r, i) => ({ r, i })).filter(({ r }) => previous && norm(r[0]) === norm(previous[0]));
    if (previous && (matches.length !== 1 || !same(previous, matches[0].r))) return conflict();
    const index = matches[0]?.i;
    if (rows.some((r, i) => i !== index && norm(r[0]) === norm(row[0]))) {
      return fail(409, 'ID sudah digunakan di Sheets.');
    }
    const cells = row.map(norm);
    for (const [i, key] of headers.entries()) {
      if (['bobot_cf', 'skor_risiko', 'cf_pakar'].includes(key) && cells[i]) {
        cells[i] = Number(cells[i].replace(',', '.'));
        if (!Number.isFinite(cells[i])) return fail(400, key + ' harus berupa angka.');
      }
    }
    if (!previous) {
      const result = await sheets(path + ':append?valueInputOption=RAW&insertDataOption=INSERT_ROWS', { values: [cells] });
      if (result.updates?.updatedRows !== 1) throw new Error();
    } else {
      const data = cells.flatMap((value, i) => norm(row[i]) === norm(previous[i]) ? [] :
        [{ range: range + column(i + 1) + (index + 2), values: [[value]] }]);
      if (data.length) {
        const result = await sheets(':batchUpdate', { valueInputOption: 'RAW', data });
        if (result.totalUpdatedCells !== data.length) throw new Error();
      }
    }
    return res.status(200).json({ ok: true, synced_to_sheets: true, message: 'Tersimpan ke Google Sheets.' });
  } catch (_) {
    return fail(502, 'Penyimpanan belum terkonfirmasi. Periksa Sheets sebelum mencoba lagi.');
  }
}

module.exports = { writeDatasetRow };
