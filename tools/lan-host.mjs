// QuizBook 局域网对端服务（电脑端）
// 用法：node tools/lan-host.mjs [端口]
// 打开 http://127.0.0.1:8787/ 就是这台电脑上的 QuizBook 页面（浏览器里用，数据存浏览器本地，
// 记录/分类会镜像到本服务的数据目录，供平板拉取）。
// 数据目录：%USERPROFILE%\.quizbook-sync

import http from 'node:http';
import dgram from 'node:dgram';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const WEB = path.join(ROOT, 'web');
const DATA = process.env.QB_DATA ? path.resolve(process.env.QB_DATA) : path.join(os.homedir(), '.quizbook-sync');
const FILES = path.join(DATA, 'files');
const PORT = Number(process.argv[2] || process.env.QB_PORT || 8787);
const MAX_BODY = 16 * 1024 * 1024;
const MAX_FILE = 8 * 1024 * 1024;

fs.mkdirSync(FILES, { recursive: true });

function readJson(name, def) {
  try {
    return JSON.parse(fs.readFileSync(path.join(DATA, name), 'utf8'));
  } catch (e) {
    return def;
  }
}
function writeJson(name, obj) {
  const tmp = path.join(DATA, name + '.tmp');
  fs.writeFileSync(tmp, JSON.stringify(obj));
  fs.renameSync(tmp, path.join(DATA, name));
}
function newCode() {
  return String(crypto.randomInt(100000, 999999));
}
function newKey() {
  return crypto.randomBytes(16).toString('hex');
}
function newId() {
  return 'pc-' + crypto.randomBytes(4).toString('hex');
}

let state = readJson('state.json', null);
if (!state || !state.code) {
  state = { id: newId(), name: '这台电脑', code: newCode(), peers: [], account: '', accountId: '', createdAt: Date.now() };
  writeJson('state.json', state);
}
if (!Array.isArray(state.peers)) state.peers = [];
if (typeof state.account !== 'string') state.account = '';

let store = readJson('store.json', null);
if (!store) store = { records: [], categories: [], files: [], updatedAt: 0, syncAt: 0, mirrorAt: 0 };

const incoming = []; // 待确认的配对 / 同步请求（内存，重启即失效）

function touchState() {
  state.updatedAt = Date.now();
  writeJson('state.json', state);
}
function touchStore(patch) {
  store.updatedAt = Date.now();
  if (patch) Object.assign(store, patch);
  writeJson('store.json', store);
}

function filePathFor(id) {
  return path.join(FILES, String(id).replace(/[^\w.-]/g, '_'));
}

function cleanupIncoming() {
  const now = Date.now();
  for (let i = incoming.length - 1; i >= 0; i--) {
    const it = incoming[i];
    const at = it.at || it.plan?.at || 0;
    if (now - at > 10 * 60 * 1000) incoming.splice(i, 1);
  }
}

function keyOk(req) {
  const k = req.headers['x-qb-key'] || '';
  return !!k && state.peers.some((p) => p.key === k);
}
function peerOf(req) {
  const k = req.headers['x-qb-key'] || '';
  return state.peers.find((p) => p.key === k) || null;
}

function json(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'content-type,x-qb-key',
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}
const ok = (res, obj) => json(res, 200, Object.assign({ ok: true }, obj));
const err = (res, code, message) => json(res, code, { ok: false, error: message });

function readBody(req) {
  return new Promise((resolve) => {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size <= MAX_BODY) chunks.push(c);
    });
    req.on('end', () => {
      const raw = Buffer.concat(chunks).toString('utf8');
      try {
        resolve(raw ? JSON.parse(raw) : {});
      } catch (e) {
        resolve({ __raw: raw, __bad: true });
      }
    });
    req.on('error', () => resolve({}));
  });
}

function lanIpList() {
  const out = [];
  for (const [name, list] of Object.entries(os.networkInterfaces())) {
    for (const a of list || []) {
      if (a.family === 'IPv4' && !a.internal) out.push(a.address);
    }
  }
  // 虚拟网卡（198.18.x、169.254.x、常见 100/211 段）排在后面，优先给用户看真实内网地址
  const rank = (ip) => {
    if (/^192\.168\.(100|211)\./.test(ip)) return 9;
    if (/^198\.18\./.test(ip)) return 8;
    if (/^169\.254\./.test(ip)) return 7;
    if (/^192\.168\./.test(ip)) return 1;
    if (/^10\./.test(ip)) return 2;
    if (/^172\.(1[6-9]|2\d|3[01])\./.test(ip)) return 3;
    return 5;
  };
  return out.sort((a, b) => rank(a) - rank(b));
}

function info() {
  return {
    id: state.id,
    name: state.name,
    // 账户名会显示在对面设备的局域网页里，好认出是同一个账户；没命名就用设备名
    account: state.account || state.name,
    accountId: state.accountId || '',
    // 配对码只在本机页面显示（/host/info），对外不公开
    port: PORT,
    version: '0.4.7',
    records: store.records.length,
    files: store.files.length,
  };
}

function exportStore(items) {
  const wantRec = !items || items.records !== false;
  const wantCat = !!items && items.categories === true;
  const picked = (items && items.files) || null;
  const out = {
    records: wantRec ? store.records : [],
    categories: wantCat ? store.categories : [],
    files: [],
    exportedAt: Date.now(),
  };
  const list = store.files.filter((f) => !picked || picked.some((x) => x.id === f.id || x.name === f.name));
  for (const f of list) {
    const p = filePathFor(f.id);
    if (!fs.existsSync(p)) continue;
    const buf = fs.readFileSync(p);
    if (buf.length > MAX_FILE) continue;
    out.files.push({ ...f, data: buf.toString('base64') });
  }
  return out;
}

function importStore(data) {
  let addRec = 0;
  let addFile = 0;
  let addCat = 0;
  const recs = (data && data.records) || [];
  for (const rec of recs) {
    if (!rec || !rec.id) continue;
    const i = store.records.findIndex((r) => r.id === rec.id);
    if (i >= 0) store.records[i] = rec; else { store.records.push(rec); addRec++; }
  }
  for (const cat of (data && data.categories) || []) {
    if (cat && cat.name && !store.categories.some((c) => c.name === cat.name)) { store.categories.push(cat); addCat++; }
  }
  for (const f of (data && data.files) || []) {
    if (!f || !f.id || !f.data) continue;
    const buf = Buffer.from(f.data, 'base64');
    if (buf.length > MAX_FILE) continue;
    fs.writeFileSync(filePathFor(f.id), buf);
    const meta = { ...f };
    delete meta.data;
    meta.size = buf.length;
    const i = store.files.findIndex((x) => x.id === f.id);
    if (i >= 0) store.files[i] = meta; else { store.files.push(meta); addFile++; }
  }
  touchStore({ syncAt: Date.now() });
  return { records: addRec, files: addFile, categories: addCat };
}

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.woff2': 'font/woff2',
};

function serveStatic(res, pathname) {
  const rel = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
  if (rel.includes('..')) { err(res, 400, 'bad path'); return; }
  const file = path.join(WEB, rel);
  fs.readFile(file, (e, buf) => {
    if (e) { err(res, 404, 'not found'); return; }
    res.writeHead(200, {
      'Content-Type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
      'Cache-Control': 'no-store',
    });
    res.end(buf);
  });
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://' + (req.headers.host || '127.0.0.1'));
  const p = url.pathname;
  const method = req.method === 'OPTIONS' ? 'OPTIONS' : req.method;

  if (method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Headers': 'content-type,x-qb-key',
      'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
      'Access-Control-Max-Age': '86400',
    });
    res.end();
    return;
  }

  // ── 对外协议（给平板用）──
  if (p === '/qb/info') return ok(res, info());

  if (p === '/qb/pair/request' && method === 'POST') {
    const body = await readBody(req);
    if (body.__bad) return err(res, 400, 'bad json');
    // code=核对屏幕上的配对码；confirm=不输码，等电脑上的人点“接受”
    const via = body.mode === 'confirm' ? 'confirm' : 'code';
    if (via === 'code' && String(body.code) !== String(state.code)) return err(res, 403, '配对码不对');
    const from = body.from || {};
    const requestId = crypto.randomBytes(6).toString('hex');
    incoming.push({ kind: 'pair', requestId, from, via, status: 'pending', key: '', at: Date.now() });
    cleanupIncoming();
    console.log('[配对] ' + (from.name || '设备') + ' (' + (from.addr || '') + ') 请求配对（' +
      (via === 'confirm' ? '无配对码，等确认' : '配对码正确') + '），等确认');
    return ok(res, { requestId });
  }

  if (p === '/qb/pair/status') {
    const it = incoming.find((x) => x.kind === 'pair' && x.requestId === url.searchParams.get('requestId'));
    if (!it) return err(res, 404, '请求不存在或已过期');
    return ok(res, { status: it.status, key: it.key || '' });
  }

  if (p === '/qb/snapshot') {
    if (!keyOk(req)) return err(res, 403, '没有配对');
    return ok(res, {
      device: { id: state.id, name: state.name },
      records: store.records.map((r) => ({
        id: r.id, title: r.title || '', category: r.category || '',
        content: String(r.content || '').slice(0, 80), size: String(r.content || '').length,
        updatedAt: r.updatedAt || '',
      })),
      categories: store.categories.map((c) => c.name),
      files: store.files.map((f) => ({ id: f.id, name: f.name, size: f.size, ext: f.ext, category: f.category || '', mime: f.mime || '' })),
    });
  }

  if (p === '/qb/sync/plan' && method === 'POST') {
    if (!keyOk(req)) return err(res, 403, '没有配对');
    const body = await readBody(req);
    if (body.__bad) return err(res, 400, 'bad json');
    const planId = crypto.randomBytes(6).toString('hex');
    incoming.push({
      kind: 'plan',
      planId,
      at: Date.now(),
      plan: {
        id: planId,
        dir: body.dir === 'push' ? 'push' : 'pull',
        from: body.from || {},
        items: body.items || {},
        preview: body.preview || {},
        status: 'pending',
        error: '',
        createdAt: Date.now(),
      },
    });
    cleanupIncoming();
    console.log('[同步] ' + (body.from?.name || '设备') + ' 请求 ' + (body.dir === 'pull' ? '拉取' : '推送'));
    return ok(res, { planId });
  }

  if (p === '/qb/sync/status') {
    if (!keyOk(req)) return err(res, 403, '没有配对');
    const it = incoming.find((x) => x.kind === 'plan' && x.plan.id === url.searchParams.get('planId'));
    if (!it) return err(res, 404, '请求不存在或已过期');
    return ok(res, { status: it.plan.status, error: it.plan.error || '' });
  }

  if (p === '/qb/sync/export') {
    if (!keyOk(req)) return err(res, 403, '没有配对');
    const it = incoming.find((x) => x.kind === 'plan' && x.plan.id === url.searchParams.get('planId'));
    if (!it) return err(res, 404, '请求不存在');
    if (it.plan.dir !== 'pull') return err(res, 400, '方向不对');
    if (it.plan.status !== 'accepted') return err(res, 409, '对方还没确认');
    const data = exportStore(it.plan.items);
    it.plan.status = 'done';
    return ok(res, { data });
  }

  if (p === '/qb/sync/import' && method === 'POST') {
    if (!keyOk(req)) return err(res, 403, '没有配对');
    const body = await readBody(req);
    if (body.__bad) return err(res, 400, 'bad json');
    const it = incoming.find((x) => x.kind === 'plan' && x.plan.id === body.planId);
    if (!it) return err(res, 404, '请求不存在');
    if (it.plan.dir !== 'push') return err(res, 400, '方向不对');
    if (it.plan.status !== 'accepted') return err(res, 409, '还没确认');
    const imported = importStore(body.data || {});
    it.plan.status = 'done';
    return ok(res, { imported });
  }

  // ── 网页侧接口（给本机浏览器页面用）──
  if (p === '/host/info') {
    return ok(res, {
      id: state.id, name: state.name, code: state.code, port: PORT, running: true,
      account: state.account || '', accountId: state.accountId || '',
      ips: lanIpList(), records: store.records.length, files: store.files.length,
    });
  }
  if (p === '/host/incoming') {
    cleanupIncoming();
    return ok(res, { items: incoming });
  }
  if (p === '/host/confirm' && method === 'POST') {
    const body = await readBody(req);
    const action = body.action === 'accept' ? 'accept' : 'reject';
    if (body.kind === 'pair') {
      const it = incoming.find((x) => x.kind === 'pair' && x.requestId === body.id);
      if (!it) return err(res, 404, '请求不存在');
      if (action === 'reject') { it.status = 'rejected'; return ok(res, {}); }
      it.status = 'accepted';
      it.key = newKey();
      const from = it.from || {};
      const peer = {
        id: from.id || ('peer-' + crypto.randomBytes(4).toString('hex')),
        name: from.name || '设备',
        addr: from.addr || '',
        port: Number(from.port) || 8787,
        key: it.key,
        lastAt: Date.now(),
      };
      const i = state.peers.findIndex((x) => x.id === peer.id);
      if (i >= 0) state.peers[i] = peer; else state.peers.push(peer);
      touchState();
      return ok(res, { peer });
    }
    if (body.kind === 'plan') {
      const it = incoming.find((x) => x.kind === 'plan' && x.plan.id === body.id);
      if (!it) return err(res, 404, '请求不存在');
      if (action === 'reject') { it.plan.status = 'rejected'; it.plan.error = '对方拒绝了'; return ok(res, {}); }
      it.plan.status = 'accepted';
      return ok(res, {});
    }
    return err(res, 400, '未知类型');
  }
  if (p === '/host/peers') {
    if (method === 'POST') {
      const body = await readBody(req);
      if (body.action === 'del') {
        state.peers = state.peers.filter((x) => x.id !== body.id);
        touchState();
        return ok(res, { peers: state.peers });
      }
      if (body.peer && body.peer.id) {
        const i = state.peers.findIndex((x) => x.id === body.peer.id);
        if (i >= 0) state.peers[i] = body.peer; else state.peers.push(body.peer);
        touchState();
      }
      return ok(res, { peers: state.peers });
    }
    return ok(res, { peers: state.peers });
  }
  if (p === '/host/store') {
    if (method === 'POST') {
      const body = await readBody(req);
      if (Array.isArray(body.records)) store.records = body.records;
      if (Array.isArray(body.categories)) store.categories = body.categories;
      touchStore({ mirrorAt: Date.now() });
      return ok(res, { records: store.records.length });
    }
    return ok(res, {
      records: store.records, categories: store.categories,
      files: store.files.map((f) => ({ id: f.id, name: f.name, size: f.size })),
      syncAt: store.syncAt, mirrorAt: store.mirrorAt, updatedAt: store.updatedAt,
    });
  }
  if (p === '/host/file' && method === 'POST') {
    const body = await readBody(req);
    if (!body.id || !body.data) return err(res, 400, '缺数据');
    const buf = Buffer.from(body.data, 'base64');
    if (buf.length > MAX_FILE) return err(res, 413, '超过 8MB');
    fs.writeFileSync(filePathFor(body.id), buf);
    const meta = { id: body.id, name: body.name || body.id, ext: body.ext || '', mime: body.mime || '', category: body.category || '', size: buf.length, updatedAt: Date.now() };
    const i = store.files.findIndex((x) => x.id === meta.id);
    if (i >= 0) store.files[i] = meta; else store.files.push(meta);
    touchStore({ mirrorAt: Date.now() });
    return ok(res, { size: buf.length });
  }
  if (p === '/host/code' && method === 'POST') {
    const body = await readBody(req);
    if (body.name) state.name = String(body.name).slice(0, 20);
    if (typeof body.account === 'string') state.account = body.account.trim().slice(0, 20);
    if (body.accountId) state.accountId = String(body.accountId).slice(0, 40);
    if (body.newCode) state.code = newCode();
    touchState();
    return ok(res, { id: state.id, name: state.name, code: state.code, account: state.account || '' });
  }

  if (p === '/qb/info.json') return ok(res, info());

  if (p.startsWith('/qb/') || p.startsWith('/host/')) return err(res, 404, '没有这个接口');

  return serveStatic(res, p);
});

server.listen(PORT, '0.0.0.0', () => {
  const ips = lanIpList();
  console.log('QuizBook 局域网对端已启动');
  console.log('  本机页面：http://127.0.0.1:' + PORT + '/');
  console.log('  配对码：' + state.code + '（设备名 ' + state.name + '）');
  console.log('  账户名：' + (state.account || '（未设置，局域网里显示设备名）'));
  if (ips.length) console.log('  局域网地址：' + ips.map((ip) => 'http://' + ip + ':' + PORT).join('  '));
  console.log('  数据目录：' + DATA);
});

// UDP 发现应答：和平板一样用 8738，收到 "QB_DISCOVER_V1" 就回一条（不含配对码）
const UDP_PORT = Number(process.env.QB_UDP_PORT || 8738);
if (UDP_PORT > 0) {
  const beacon = dgram.createSocket('udp4');
  beacon.on('message', (msg, rinfo) => {
    if (String(msg).trim() !== 'QB_DISCOVER_V1') return;
    const reply = Buffer.from(JSON.stringify({
      app: 'quizbook',
      id: state.id,
      name: state.name,
      account: state.account || '',
      port: PORT,
    }));
    beacon.send(reply, rinfo.port, rinfo.address, () => {});
  });
  beacon.on('error', (e) => console.log('  UDP 发现未启动：' + e.message));
  beacon.bind(UDP_PORT);
}
