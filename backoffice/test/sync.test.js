const { test } = require('node:test');
const assert = require('node:assert/strict');
const { generateKeyPairSync } = require('node:crypto');
const write = require('../api/sheets-write');
const faq = require('../api/faq');
const dataset = require('../api/dataset');

async function request(handler, body, token = 'fake') {
  const res = {
    setHeader() {},
    status(code) { this.code = code; return this; },
    json(data) { this.data = data; },
  };
  await handler({ method: body ? 'POST' : 'GET', headers: { 'x-admin-token': token }, body }, res);
  return res;
}
const row = { tabId: '2_Indikator_Gejala', headers: ['id', 'nama_gejala'],
  previous: ['G1', 'lama'], row: ['G1', 'baru'] };
process.env.BACKOFFICE_ADMIN_TOKEN = 'fake';
delete process.env.GOOGLE_SERVICE_ACCOUNT_JSON;
process.env.ALERG_SHEET_ID = 'test';

test('missing configuration and legacy bulk payload never report success', async () => {
  assert.equal((await request(write, row, '')).code, 401);
  assert.equal((await request(write, row)).data.synced_to_sheets, false);
  assert.equal((await request(write, { tabId: row.tabId, rows: [row.row] })).code, 400);
});

test('only edited cells are written and stale snapshots are rejected', async (t) => {
  const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  process.env.GOOGLE_SERVICE_ACCOUNT_JSON = JSON.stringify({
    client_email: 'fixture@example.invalid', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
  });
  const writes = [];
  t.mock.method(global, 'fetch', async (url, opts) => {
    if (url.includes('oauth2')) return Response.json({ access_token: 'fake' });
    if (opts.method === 'GET') return Response.json({values: [row.headers, ['G2','foo'], row.previous]});
    writes.push(JSON.parse(opts.body));
    if (url.includes(':append')) return Response.json({ updates: { updatedRows: 1 } });
    return Response.json({ totalUpdatedCells: 1 });
  });
  assert.equal((await request(write, { ...row, previous: ['G1','stale'] })).code, 409);
  assert.equal((await request(write, { ...row, previous: null })).code, 409);
  assert.equal((await request(write, row)).data.synced_to_sheets, true);
  assert.deepEqual(writes, [{ valueInputOption: 'RAW', data: [{range: "'2_Indikator_Gejala'!B3", values: [['baru']]}] }]);
  assert.equal((await request(write, { ...row, previous: null, row: ['G3','test'] })).code, 200);
  assert.deepEqual(writes[1], { values: [['G3','test']] });
});

test('FAQ saves use the displayed revision and distinguish empty from invalid', async (t) => {
  process.env.GITHUB_TOKEN = 'fake';
  let updated;
  t.mock.method(global, 'fetch', async (url, opts) => {
    if (opts.method === 'PUT') {
      updated = JSON.parse(Buffer.from(JSON.parse(opts.body).content, 'base64').toString());
      return Response.json({ content: { sha:'v2' } });
    }
    return Response.json({sha:'v1', content:Buffer.from('[]').toString('base64')});
  });
  const {revision} = (await request(faq)).data;
  assert.equal(revision, 'v1');
  assert.equal((await request(faq, { items:[], revision:'old' })).code, 409);
  assert.equal((await request(faq, { items:[{label:' '}], revision })).code, 400);
  const saved = await request(faq, {items:[{ label:' Tes ', prompt:' ', answer:' Ya ' }], revision});
  assert.equal(updated[0].prompt,'Tes');
  assert.equal(saved.data.revision,'v2');
  assert.equal(updated[0].answer,'Ya');
  await request(faq, { items:[], revision });
  assert.deepEqual(updated, []);
});

test('incomplete dataset is not published', async (t) => {
  t.mock.method(global, 'fetch', async () => new Response('id,nama'));
  assert.equal((await request(dataset)).code, 502);
});

test('admin chat events retain timing without sending patient text to the log', async (t) => {
  t.mock.method(require('../api/_keys'), 'getActiveConfigs', async () => [
    { provider:'openai', model:'fixture', apiKey:'fake', baseUrl:'https://example.invalid' }
  ]);
  const chat = require('../api/chat');
  process.env.GITHUB_TOKEN = 'fake';
  let events;
  t.mock.method(global, 'fetch', async (url, options) => {
    if (url.endsWith('/chat/completions')) {
      return Response.json({choices:[{message:{content:'private reply'}}]});
    }
    if (options.method === 'PUT') {
      events = JSON.parse(Buffer.from(JSON.parse(options.body).content, 'base64').toString());
    }
    return new Response('', { status:404 });
  });
  const response = await request(chat, {prompt:'private question'});
  assert.equal(response.data.answer, 'private reply');
  assert.equal(events.length,1);
  assert.equal(events[0].status,'OK');
  assert.equal(typeof events[0].latencyMs, 'number');
  assert.ok(!JSON.stringify(events).includes('private'));
});
