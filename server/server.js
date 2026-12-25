// QuizBook 服务端：单进程、零运行时依赖（docx 解析自己实现）
// 用法：node server/server.js  （默认 8730，监听 0.0.0.0）
import http from 'node:http';
import https from 'node:https';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { ensureDir, listBanks, readBank, appendAttempts } from './lib/store.js';
import { startAuthCenterOrConnect, authFetch, authenticate } from './lib/auth-client.js';
import { checkSync, commitSync, getSyncState } from './lib/sync.js';
import { createFeedback, listFeedback, listFeedbackHistory, getFeedback, setFeedbackStatus, listMyFeedback, getMyFeedback, addFeedbackUpdate } from './lib/feedback.js';
import { openDb, dbPathOf } from './lib/db.js';
import { migrateIfNeeded } from './lib/migrate.js';
import { createDesktopBridge } from './lib/desktop-bridge.js';
import { createDesktopUpdater } from './lib/desktop-update.js';
import { ensureShadowAccount, findShadowAccount, markShadowPasswordSet } from './lib/shadow.js';
import { getInviteConfig } from '../auth-center/lib/auth.js';
import { openAuthDb } from '../auth-center/lib/db.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(__dirname, '..');
const WEB = path.join(ROOT, 'web');
const DATA = process.env.QUIZBOOK_DATA ? path.resolve(process.env.QUIZBOOK_DATA) : path.join(ROOT, 'data');
const PORT = Number(process.env.QUIZBOOK_PORT || 8730);
const HOST = String(process.env.QUIZBOOK_HOST || '127.0.0.1');
const MAX_BODY = 2 * 1024 * 1024;
const AUTH_WINDOW = 10 * 60 * 1000;
const AUTH_MAX_FAILS = 15;
const ACCOUNT_MAX_FAILS = 10;
const authFails = new Map();
const accountFails = new Map();
const desktopUpdater = process.env.QUIZBOOK_DESKTOP === '1'
  ? createDesktopUpdater({ root: ROOT })
  : null;

// 健康检查用的版本号：以 android/version.txt 为准，文件缺失或为空时回退。
function appVersion() {
  try {
    const v = fs.readFileSync(path.join(ROOT, 'android', 'version.txt'), 'utf8').trim();
    if (v) return v;
  } catch (e) {}
  return '0.7.2';
}

function isLoopback(addr) {
  const a = String(addr || '');
  return a === '127.0.0.1' || a === '::1' || a === '::ffff:127.0.0.1';
}

function authIp(req) {
  const remote = String(req.socket.remoteAddress || 'unknown');
  // 经过 Tailscale Serve 时所有请求都来自回环，用它的身份头按用户限流；
  // 只在回环连接上信任这个头，避免局域网直连伪造。
  if (isLoopback(remote)) {
    const who = String(req.headers['tailscale-user-login'] || '').trim();
    if (who) return 'ts:' + who.slice(0, 80);
  }
  return remote;
}

function accountKey(name) {
  return String(name || '').trim().toLowerCase().slice(0, 40);
}

function accountBlocked(name) {
  const key = accountKey(name);
  if (!key) return false;
  const rec = accountFails.get(key);
  if (!rec) return false;
  if (rec.reset < Date.now()) { accountFails.delete(key); return false; }
  return rec.count >= ACCOUNT_MAX_FAILS;
}

function noteAccountFail(name) {
  const key = accountKey(name);
  if (!key) return;
  const now = Date.now();
  const rec = accountFails.get(key);
  if (!rec || rec.reset < now) accountFails.set(key, { count: 1, reset: now + AUTH_WINDOW });
  else rec.count += 1;
}

function noteAccountOk(name) {
  const key = accountKey(name);
  if (key) accountFails.delete(key);
}

function authBlocked(req) {
  const rec = authFails.get(authIp(req));
  if (!rec) return false;
  if (rec.reset < Date.now()) { authFails.delete(authIp(req)); return false; }
  return rec.count >= AUTH_MAX_FAILS;
}

function noteAuthFail(req) {
  const ip = authIp(req);
  const now = Date.now();
  const rec = authFails.get(ip);
  if (!rec || rec.reset < now) authFails.set(ip, { count: 1, reset: now + AUTH_WINDOW });
  else rec.count += 1;
}

function noteAuthOk(req) {
  authFails.delete(authIp(req));
}

ensureDir(DATA);
openDb(DATA);
const migration = migrateIfNeeded(DATA);
// 先把旧 data.json 用户落进 quizbook.db，供 auth-center 首次启动时迁入 auth.db。
// 启动/连接账号中心（进程内随机端口，或 QUIZBOOK_AUTH_URL 指向外部实例）。
const authCenter = await startAuthCenterOrConnect({ dataDir: DATA });
const DESKTOP = process.env.QUIZBOOK_DESKTOP === '1';
const desktopBridge = DESKTOP ? createDesktopBridge({
  dataDir: DATA,
  localPort: PORT,
  certPaths: [
    process.env.QUIZBOOK_DESKTOP_CERT,
    path.join(ROOT, 'server-cert.cer'),
    path.join(ROOT, 'android', 'server-cert.cer'),
  ],
}) : null;

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.webmanifest': 'application/manifest+json',
  '.txt': 'text/plain; charset=utf-8',
};

function send(res, code, body, type = 'application/json; charset=utf-8') {
  res.writeHead(code, {
    'Content-Type': type,
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'Strict-Transport-Security': 'max-age=15552000',
  });
  res.end(body);
}

const json = (res, code, obj) => send(res, code, JSON.stringify(obj));

function readBody(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) { reject(new Error('body too large')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

function queryParams(req) {
  const u = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const out = {};
  u.searchParams.forEach((v, k) => { out[k] = v; });
  return out;
}

async function api(req, res, pathname) {
  if (req.method === 'OPTIONS') return send(res, 204, '');
  const override = String(req.headers['x-http-method-override'] || '').toUpperCase();
  if (['PATCH', 'DELETE', 'PUT'].includes(override)) req.method = override;

  // 健康检查：不需要登录，放在所有鉴权判断之前
  if (pathname === '/api/v1/health' && req.method === 'GET') {
    return json(res, 200, {
      ok: true,
      version: appVersion(),
      time: new Date().toISOString(),
      uptimeSec: Math.floor(process.uptime()),
    });
  }

  if (pathname === '/api/v1/auth/status' && req.method === 'GET') {
    const r = await authFetch('/api/v1/auth/status', { method: 'GET', ip: authIp(req) }, req);
    return json(res, r.status, { ok: true, ...(r.json || {}) });
  }

  // Windows 桌面版本地更新接口：只在本机回环、桌面模式下可用，不需要登录
  if (desktopUpdater && pathname.startsWith('/api/v1/desktop/update/')) {
    if (!isLoopback(req.socket.remoteAddress)) return json(res, 403, { ok: false, error: '仅本机可用' });
    if (pathname === '/api/v1/desktop/update/check' && req.method === 'GET') {
      return json(res, 200, await desktopUpdater.check());
    }
    if (pathname === '/api/v1/desktop/update/start' && req.method === 'POST') {
      let body = {};
      try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { body = {}; }
      const r = await desktopUpdater.start(body && body.tag);
      return json(res, r.ok ? 200 : 400, r);
    }
    if (pathname === '/api/v1/desktop/update/status' && req.method === 'GET') {
      return json(res, 200, desktopUpdater.status());
    }
    return json(res, 404, { ok: false, error: 'no route', path: pathname });
  }

  if (pathname === '/api/v1/auth/register' && req.method === 'POST') {
    if (authBlocked(req)) return json(res, 429, { ok: false, error: '尝试次数太多，请 10 分钟后再试' });
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const r = await authFetch('/api/v1/auth/register', { method: 'POST', body: body || {}, ip: authIp(req) }, req);
    if (r.status === 200) {
      noteAuthOk(req);
      return json(res, 200, { ok: true, ...(r.json || {}) });
    }
    noteAuthFail(req);
    return json(res, r.status || 400, r.json || { ok: false, error: String(r.text || 'bad request') });
  }

  if (pathname === '/api/v1/auth/login' && req.method === 'POST') {
    if (authBlocked(req)) return json(res, 429, { ok: false, error: '尝试次数太多，请 10 分钟后再试' });
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const name = String((body && body.name) || '').trim();
    if (accountBlocked(name)) return json(res, 429, { ok: false, error: '尝试次数太多，请 10 分钟后再试' });
    const r = await authFetch('/api/v1/auth/login', { method: 'POST', body: body || {}, ip: authIp(req) }, req);
    if (r.status === 200) {
      noteAuthOk(req);
      noteAccountOk(name);
      return json(res, 200, { ok: true, ...(r.json || {}) });
    }
    noteAuthFail(req);
    noteAccountFail(name);
    return json(res, r.status || 401, r.json || { ok: false, error: String(r.text || 'bad request') });
  }

  // 统一账号登录：前端用 PKCE 拿到授权码 code，这里换成 app=quizbook 的会话 token，
  // 并在本地 quizbook.db 建/取影子账号映射。放在 authenticate 之前，属于公开路由。
  if (pathname === '/api/v1/auth/exchange' && req.method === 'POST') {
    let body = {};
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const redirectUri = String(body.redirect_uri || 'quizbook://auth/callback');
    const r = await authFetch('/api/v1/oauth/token', {
      method: 'POST',
      body: {
        grant_type: 'authorization_code',
        code: body.code,
        client_id: 'quizbook',
        redirect_uri: redirectUri,
        code_verifier: body.code_verifier,
      },
      ip: authIp(req),
    });
    if (r.status !== 200 || !r.json || !r.json.ok) {
      return json(res, r.status || 400, r.json || { ok: false, error: String(r.text || 'bad request') });
    }
    const shadow = ensureShadowAccount(DATA, r.json.user || {});
    const user = Object.assign({}, r.json.user, {
      name: shadow.localName,
      shadowId: shadow.localUid,
      shadowName: shadow.localName,
      isShadow: true,
      localPasswordSet: !!shadow.localPasswordSet,
    });
    return json(res, 200, { ok: true, token: r.json.token, app: 'quizbook', user });
  }

  const authToken = String(req.headers.authorization || '').replace(/^Bearer\s+/i, '');
  const user = await authenticate(authToken, authIp(req), req);
  if (!user) return json(res, 401, { ok: false, error: '请先登录' });

  // 初始密码账号：改密前只能看自己是谁、改密码、改账号名，其他接口一律挡住
  if (user.mustChangePassword &&
      pathname !== '/api/v1/auth/me' &&
      pathname !== '/api/v1/auth/change-password' &&
      pathname !== '/api/v1/auth/change-name') {
    return json(res, 403, { ok: false, error: '请先修改初始密码', code: 'must_change_password' });
  }

  if (pathname === '/api/v1/auth/me') {
    const r = await authFetch('/api/v1/auth/me', { method: 'GET', token: authToken, ip: authIp(req) }, req);
    return json(res, r.status, r.json || { ok: false, error: String(r.text || 'no route') });
  }

  if (pathname === '/api/v1/auth/change-password' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const r = await authFetch('/api/v1/auth/change-password', { method: 'POST', body: body || {}, token: authToken, ip: authIp(req) }, req);
    return json(res, r.status, r.json || { ok: false, error: String(r.text || 'bad request') });
  }

  if (pathname === '/api/v1/auth/change-name' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const r = await authFetch('/api/v1/auth/change-name', { method: 'POST', body: body || {}, token: authToken, ip: authIp(req) }, req);
    return json(res, r.status, r.json || { ok: false, error: String(r.text || 'bad request') });
  }

  // 影子账号设置本地密码：只有本地映射表里有的统一账号能调；成功后标记已设密码，
  // 之后即可用「账号 + 本地密码」走普通 /auth/login 登录。
  if (pathname === '/api/v1/auth/set-local-password' && req.method === 'POST') {
    let body = {};
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const shadow = findShadowAccount(DATA, user.id);
    if (!shadow) return json(res, 403, { ok: false, error: '这不是统一账号绑定的影子账号' });
    const r = await authFetch('/api/v1/auth/set-password', {
      method: 'POST',
      body: { newPassword: body.newPassword },
      token: authToken,
      ip: authIp(req),
    });
    if (r.status !== 200 || !r.json || !r.json.ok) {
      return json(res, r.status || 400, r.json || { ok: false, error: String(r.text || 'bad request') });
    }
    markShadowPasswordSet(DATA, user.id);
    const merged = Object.assign({}, r.json.user || {}, {
      name: shadow.localName,
      shadowId: shadow.localUid,
      shadowName: shadow.localName,
      isShadow: true,
      localPasswordSet: true,
    });
    return json(res, 200, { ok: true, user: merged });
  }

  if (pathname === '/api/v1/auth/logout' && req.method === 'POST') {
    const r = await authFetch('/api/v1/auth/logout', { method: 'POST', body: {}, token: authToken, ip: authIp(req) }, req);
    return json(res, r.status, r.json || { ok: false, error: String(r.text || 'bad request') });
  }

  if (pathname === '/api/v1/feedback' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    try {
      const r = createFeedback(DATA, user, body || {});
      return json(res, 200, { ok: true, ...r });
    } catch (e) {
      return json(res, e.status || 400, { ok: false, error: String(e.message || e) });
    }
  }

  if (pathname === '/api/v1/feedback' && req.method === 'GET') {
    try {
      return json(res, 200, { ok: true, ...listMyFeedback(DATA, user) });
    } catch (e) {
      return json(res, e.status || 500, { ok: false, error: String(e.message || e) });
    }
  }

  const myFeedbackMatch = pathname.match(/^\/api\/v1\/feedback\/([A-Za-z0-9_-]+)$/);
  if (myFeedbackMatch && req.method === 'GET') {
    try {
      const feedback = getMyFeedback(DATA, user, myFeedbackMatch[1]);
      return json(res, 200, { ok: true, feedback });
    } catch (e) {
      return json(res, e.status || 500, { ok: false, error: String(e.message || e) });
    }
  }

  if (pathname === '/api/v1/admin/feedback' && req.method === 'GET') {
    try {
      const q = queryParams(req);
      return json(res, 200, { ok: true, ...listFeedback(DATA, user, { status: q.status, q: q.q, category: q.category }) });
    } catch (e) {
      return json(res, e.status || 500, { ok: false, error: String(e.message || e) });
    }
  }

  // 历史修复记录检索（必须放在 /:id 泛匹配之前）
  if (pathname === '/api/v1/admin/feedback/history' && req.method === 'GET') {
    try {
      const q = queryParams(req);
      return json(res, 200, { ok: true, ...listFeedbackHistory(DATA, user, { status: q.status, q: q.q, category: q.category }) });
    } catch (e) {
      return json(res, e.status || 500, { ok: false, error: String(e.message || e) });
    }
  }

  const fbUpdateMatch = pathname.match(/^\/api\/v1\/admin\/feedback\/([A-Za-z0-9_-]+)\/updates$/);
  if (fbUpdateMatch && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    try {
      const r = addFeedbackUpdate(DATA, user, fbUpdateMatch[1], body || {});
      return json(res, 200, { ok: true, ...r });
    } catch (e) {
      return json(res, e.status || 400, { ok: false, error: String(e.message || e) });
    }
  }

  const fbStatusMatch = pathname.match(/^\/api\/v1\/admin\/feedback\/([A-Za-z0-9_-]+)\/status$/);
  if (fbStatusMatch && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    try {
      const r = setFeedbackStatus(DATA, user, fbStatusMatch[1], body || {});
      return json(res, 200, { ok: true, ...r });
    } catch (e) {
      return json(res, e.status || 400, { ok: false, error: String(e.message || e) });
    }
  }

  const fbMatch = pathname.match(/^\/api\/v1\/admin\/feedback\/([A-Za-z0-9_-]+)$/);
  if (fbMatch && req.method === 'GET') {
    try {
      const fb = getFeedback(DATA, user, fbMatch[1]);
      return json(res, 200, { ok: true, feedback: fb });
    } catch (e) {
      return json(res, e.status || 500, { ok: false, error: String(e.message || e) });
    }
  }

  // 管理面板：账号/角色/邀请码由 auth-center 判定；这里只合并本地题库数量与同步指针统计。
  if (pathname === '/api/v1/admin/state' && req.method === 'GET') {
    const r = await authFetch('/api/v1/admin/state', { method: 'GET', token: authToken, ip: authIp(req) }, req);
    if (r.status !== 200) return json(res, r.status, r.json || { ok: false, error: String(r.text || 'no route') });
    const st = r.json || {};
    const local = openDb(DATA);
    const banks = new Map(local.prepare('SELECT owner_id, COUNT(*) AS n FROM banks GROUP BY owner_id').all()
      .map((x) => [x.owner_id, Number(x.n) || 0]));
    const syncs = new Map(local.prepare('SELECT user_id, seq, latest_at FROM sync_state').all()
      .map((x) => [x.user_id, x]));
    const users = (st.users || []).map((u) => {
      const s = syncs.get(u.id);
      return Object.assign({}, u, {
        banks: banks.get(u.id) || 0,
        seq: s ? Number(s.seq) || 0 : 0,
        lastSyncAt: (s && s.latest_at) || '',
      });
    });
    return json(res, 200, { ok: true, me: st.me, users, admins: st.admins, invite: st.invite });
  }

  if (pathname === '/api/v1/admin/role' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const r = await authFetch('/api/v1/admin/role', { method: 'POST', body: body || {}, token: authToken, ip: authIp(req) }, req);
    return json(res, r.status, r.json || { ok: false, error: String(r.text || 'bad request') });
  }

  if (pathname === '/api/v1/admin/invite' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const r = await authFetch('/api/v1/admin/invite', { method: 'POST', body: body || {}, token: authToken, ip: authIp(req) }, req);
    return json(res, r.status, r.json || { ok: false, error: String(r.text || 'bad request') });
  }

  if (pathname === '/api/v1/sync/state' && req.method === 'GET') {
    try {
      return json(res, 200, getSyncState(DATA, user));
    } catch (e) {
      return json(res, e.status || 500, { ok: false, error: String(e.message || e) });
    }
  }

  if (pathname === '/api/v1/sync/check' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    try {
      return json(res, 200, checkSync(DATA, user, body || {}));
    } catch (e) {
      return json(res, e.status || 400, { ok: false, error: String(e.message || e) });
    }
  }

  if (pathname === '/api/v1/sync/commit' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    try {
      const r = commitSync(DATA, user, body || {});
      return json(res, r.ok ? 200 : 409, r);
    } catch (e) {
      return json(res, e.status || 400, { ok: false, error: String(e.message || e) });
    }
  }

  if (pathname === '/api/v1/banks' && req.method === 'GET') {
    return json(res, 200, { ok: true, banks: listBanks(DATA, { userId: user.id }) });
  }

  const bankMatch = pathname.match(/^\/api\/v1\/banks\/([A-Za-z0-9_-]+)$/);
  if (bankMatch && req.method === 'GET') {
    const bank = readBank(DATA, bankMatch[1]);
    if (!bank) return json(res, 404, { ok: false, error: 'not found' });
    if (bank.ownerId !== user.id) return json(res, 403, { ok: false, error: '无权访问这个题库' });
    return json(res, 200, { ok: true, bank });
  }

  if (pathname === '/api/v1/attempts' && req.method === 'POST') {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { return json(res, 400, { ok: false, error: 'bad json' }); }
    const list = (body && body.attempts) || [];
    appendAttempts(DATA, user.id, list);
    return json(res, 200, { ok: true, accepted: list.length });
  }




  return json(res, 404, { ok: false, error: 'no route', path: pathname });
}

function serveStatic(req, res, pathname) {
  let p = pathname === '/' ? '/index.html' : pathname;
  p = decodeURIComponent(p);
  if (p.includes('..')) return send(res, 400, 'bad path', 'text/plain');
  const file = path.join(WEB, p);
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) {
    return send(res, 404, 'not found', 'text/plain');
  }
  res.writeHead(200, {
    'Content-Type': MIME[path.extname(file)] || 'application/octet-stream',
    'Cache-Control': 'no-cache',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'Strict-Transport-Security': 'max-age=15552000',
  });
  fs.createReadStream(file).pipe(res);
}

async function desktopApi(req, res, pathname) {
  if (!desktopBridge || !isLoopback(req.socket.remoteAddress)) return false;
  if (pathname === '/api/v1/desktop/config' && req.method === 'GET') {
    json(res, 200, { ok: true, desktop: true, server: desktopBridge.getServer(), hasCert: desktopBridge.hasPinnedCert() });
    return true;
  }
  if (pathname === '/api/v1/desktop/server' && req.method === 'POST') {
    let body;
    try { body = JSON.parse((await readBody(req)) || '{}'); }
    catch (e) { json(res, 400, { ok: false, error: 'bad json' }); return true; }
    try {
      const server = desktopBridge.setServer(body && body.server);
      json(res, 200, { ok: true, server, hasCert: desktopBridge.hasPinnedCert() });
    } catch (e) {
      json(res, 400, { ok: false, error: String(e.message || e) });
    }
    return true;
  }
  if (pathname.startsWith('/api/v1/desktop/update/')) return false;
  if (pathname.startsWith('/api/v1/desktop/')) {
    json(res, 404, { ok: false, error: 'no route' });
    return true;
  }
  return false;
}

const handler = async (req, res) => {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const pathname = url.pathname;
  try {
if (desktopBridge || desktopUpdater) {
      if (pathname === '/desktop-config.js') {
        const cfg = { desktop: true };
        if (desktopBridge) {
          cfg.server = desktopBridge.getServer();
          cfg.hasCert = desktopBridge.hasPinnedCert();
        }
        if (desktopUpdater) {
          const upd = desktopUpdater.config();
          cfg.version = upd.version;
          cfg.canUpdate = upd.canUpdate;
        }
        res.writeHead(200, {
          'Content-Type': 'application/javascript; charset=utf-8',
          'Cache-Control': 'no-store',
          'X-Content-Type-Options': 'nosniff',
        });
        res.end('window.__QB_DESKTOP = ' + JSON.stringify(cfg) + ';');
        return;
      }
      if (desktopBridge) {
        if (!pathname.startsWith('/api/v1/desktop/update/') && await desktopApi(req, res, pathname)) return;
        if (isLoopback(req.socket.remoteAddress) && pathname.startsWith('/api/') &&
            !pathname.startsWith('/api/v1/desktop/') && desktopBridge.getServer()) {
          if (desktopBridge.forward(req, res, url)) return;
        }
      }
    }
    if (pathname.startsWith('/api/')) return await api(req, res, pathname);
    return serveStatic(req, res, pathname);
  } catch (e) {
    console.error('[api]', e);
    json(res, 500, { ok: false, error: String(e.message || e) });
  }
};

// 有证书就走 HTTPS（自签也可以）：浏览器会警告，手机 App 里走内置证书固定，不需要 CA。
// 默认读 server/certs/，也可以用 QUIZBOOK_TLS_CERT / QUIZBOOK_TLS_KEY 指向别处。
const TLS_CERT = process.env.QUIZBOOK_TLS_CERT
  ? path.resolve(process.env.QUIZBOOK_TLS_CERT) : path.join(__dirname, 'certs', 'server-cert.pem');
const TLS_KEY = process.env.QUIZBOOK_TLS_KEY
  ? path.resolve(process.env.QUIZBOOK_TLS_KEY) : path.join(__dirname, 'certs', 'server-key.pem');
// 测试或由反向代理终结 TLS 时用 QUIZBOOK_NO_TLS=1 强制走 http
const useTls = !process.env.QUIZBOOK_NO_TLS && fs.existsSync(TLS_CERT) && fs.existsSync(TLS_KEY);
const server = useTls
  ? https.createServer({ cert: fs.readFileSync(TLS_CERT), key: fs.readFileSync(TLS_KEY) }, handler)
  : http.createServer(handler);

server.listen(PORT, HOST, () => {
  const scheme = useTls ? 'https' : 'http';
  const ips = Object.values(os.networkInterfaces()).flat()
    .filter((n) => n && n.family === 'IPv4' && !n.internal)
    .map((n) => n.address);
  console.log(`QuizBook server: ${scheme}://localhost:${PORT}`);
  if (HOST === '0.0.0.0') {
    ips.forEach((ip) => console.log(`  局域网: ${scheme}://${ip}:${PORT}`));
  } else {
    console.log(`  只监听 ${HOST}:${PORT}；本机或反向代理才能访问`);
    console.log(`  要直接局域网/公网访问：$env:QUIZBOOK_HOST='0.0.0.0'`);
    console.log(`  反向代理示例：deploy/Caddyfile`);
  }
  if (useTls) {
    console.log(`  TLS: ${TLS_CERT}（自签证书需在 App 里内置 server-cert.cer）`);
  }
  console.log(`  data: ${DATA}`);
  console.log(`  数据库: ${dbPathOf(DATA)}（SQLite；备份时复制这个文件）`);
  if (migration && !migration.skipped) {
    console.log(`  已把旧数据迁进 SQLite：账号 ${migration.users} · 题库 ${migration.banks} · 题目 ${migration.questions} · 记录 ${migration.attempts} · 同步 ${migration.sync}`);
  }
  const invite = getInviteConfig(DATA);
  console.log(invite.required
    ? `  群组邀请码: ${invite.code}（注册要填；「我的 → 管理」或 tools/admin.mjs invite-required off 可关掉）`
    : '  群组邀请码: 已关闭（注册不用填邀请码）');
  console.log('  管理员: 注册一律是普通成员；还没有管理员时用 tools/admin.mjs role <账号> admin 提升，之后可在网页「我的 → 管理」里调整');
  // 老库升级上来的人全是 member：没有管理员时网页管理面板打不开，启动时直接提示一句
  try {
    const authDb = openAuthDb(DATA);
    const total = Number(authDb.prepare('SELECT COUNT(*) AS n FROM users').get().n) || 0;
    const admins = Number(authDb.prepare("SELECT COUNT(*) AS n FROM users WHERE role = 'admin'").get().n) || 0;
    if (total && !admins) {
      console.log('  注意: 现在还没有管理员，网页管理面板进不去；先设一个：');
      console.log('        node tools/admin.mjs role <账号> admin');
    }
  } catch (e) {}
});
