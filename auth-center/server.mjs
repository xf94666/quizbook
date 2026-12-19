// 账号中心独立服务：独立进程、独立数据库 data/auth.db，零第三方依赖。
// 用法：node auth-center/server.mjs （默认 127.0.0.1:18731）
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { openAuthDb, closeAuthDb } from './lib/db.js';
import {
  accountStatus, register, login, resolveAuth, publicUser, getInviteConfig,
  changePassword, changeName, listSessions, getSession, revokeSession, isAdminForApp,
  setPassword,
} from './lib/auth.js';
import {
  authorizeInfo, consentStatus, consent, exchangeToken, listAuthorizations, revokeAuthorization,
} from './lib/oauth.js';
import {
  adminOverview, setUserRole, updateInvite, listAccounts, setGlobalRole,
  listApps, createApp, listMembers, upsertMember,
} from './lib/admin.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(__dirname, '..');
const WEB = path.join(__dirname, 'web');

const MAX_BODY = 2 * 1024 * 1024;
const AUTH_WINDOW = 10 * 60 * 1000;
const AUTH_MAX_FAILS = 15;
const ACCOUNT_MAX_FAILS = 10;

function isLoopback(addr) {
  const a = String(addr || '');
  return a === '127.0.0.1' || a === '::1' || a === '::ffff:127.0.0.1';
}

function clientIp(req) {
  const remote = String(req.socket.remoteAddress || 'unknown');
  // 只在回环连接上信任 X-Forwarded-For，取第一个 IP，避免局域网直连伪造。
  if (isLoopback(remote)) {
    const xff = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim();
    if (xff) return xff;
  }
  return remote;
}

function accountKey(name) {
  return String(name || '').trim().toLowerCase().slice(0, 40);
}

function createRateLimit() {
  const ipFails = new Map();
  const accFails = new Map();
  const blockedIp = (ip) => {
    const rec = ipFails.get(ip);
    if (!rec) return false;
    if (rec.reset < Date.now()) { ipFails.delete(ip); return false; }
    return rec.count >= AUTH_MAX_FAILS;
  };
  const blockedAccount = (name) => {
    const key = accountKey(name);
    if (!key) return false;
    const rec = accFails.get(key);
    if (!rec) return false;
    if (rec.reset < Date.now()) { accFails.delete(key); return false; }
    return rec.count >= ACCOUNT_MAX_FAILS;
  };
  const noteIp = (ip, ok) => {
    const now = Date.now();
    if (ok) { ipFails.delete(ip); return; }
    const rec = ipFails.get(ip);
    if (!rec || rec.reset < now) ipFails.set(ip, { count: 1, reset: now + AUTH_WINDOW });
    else rec.count += 1;
  };
  const noteAccount = (name, ok) => {
    const key = accountKey(name);
    if (!key) return;
    const now = Date.now();
    if (ok) { accFails.delete(key); return; }
    const rec = accFails.get(key);
    if (!rec || rec.reset < now) accFails.set(key, { count: 1, reset: now + AUTH_WINDOW });
    else rec.count += 1;
  };
  return { blockedIp, blockedAccount, noteIp, noteAccount };
}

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

function securityHeaders(res, type = 'application/json; charset=utf-8') {
  res.writeHead(200, {
    'Content-Type': type,
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'Strict-Transport-Security': 'max-age=15552000',
  });
}

function sendJson(res, code, obj) {
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'Strict-Transport-Security': 'max-age=15552000',
  });
  res.end(JSON.stringify(obj));
}

function errorJson(res, e, fallback = 400) {
  sendJson(res, e.status || fallback, { ok: false, error: String(e.message || e) });
}

function bearer(req) {
  const h = String(req.headers.authorization || '');
  const m = h.match(/^Bearer\s+(.+)$/i);
  return m ? m[1].trim() : '';
}

function requestApp(req, body) {
  return String((body && body.app) || req.headers['x-auth-app'] || 'quizbook');
}

export async function createAuthServer({ dataDir, host = '127.0.0.1', port = 0 } = {}) {
  if (!dataDir) throw new Error('createAuthServer: dataDir is required');
  fs.mkdirSync(dataDir, { recursive: true });
  const db = openAuthDb(dataDir);
  const rl = createRateLimit();

  const handler = async (req, res) => {
    const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
    const pathname = url.pathname;
    try {
      if (!pathname.startsWith('/api/')) return serveStatic(req, res, pathname);

      // 健康检查：不需要登录；允许跨域探测（浏览器/多服务器状态检测），处理 OPTIONS 预检。
      if (pathname === '/api/v1/health') {
        if (req.method === 'OPTIONS') {
          res.writeHead(204, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'GET, OPTIONS',
            'Access-Control-Allow-Headers': 'Content-Type',
            'Cache-Control': 'no-store',
          });
          return res.end('');
        }
        if (req.method === 'GET') {
          res.writeHead(200, {
            'Content-Type': 'application/json; charset=utf-8',
            'Cache-Control': 'no-store',
            'Access-Control-Allow-Origin': '*',
            'X-Content-Type-Options': 'nosniff',
            'X-Frame-Options': 'DENY',
            'Referrer-Policy': 'no-referrer',
          });
          return res.end(JSON.stringify({ ok: true, service: 'auth-center' }));
        }
      }

      if (req.method === 'OPTIONS') {
        res.writeHead(204, { 'Access-Control-Allow-Origin': '*' });
        return res.end('');
      }

      if (pathname === '/api/v1/auth/status' && req.method === 'GET') {
        return sendJson(res, 200, { ok: true, ...accountStatus(dataDir) });
      }

      // OAuth：公开查询应用回调是否可用
      if (pathname === '/api/v1/oauth/authorize-info' && req.method === 'GET') {
        const clientId = url.searchParams.get('client_id') || '';
        const redirectUri = url.searchParams.get('redirect_uri') || '';
        try { return sendJson(res, 200, authorizeInfo(db, { clientId, redirectUri })); }
        catch (e) { return errorJson(res, e, 400); }
      }

      // OAuth：授权码换 token（公开，不走 Bearer）
      if (pathname === '/api/v1/oauth/token' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = exchangeToken(db, dataDir, body, {
            ip: clientIp(req), userAgent: String(req.headers['user-agent'] || ''),
          });
          return sendJson(res, 200, r);
        } catch (e) { return errorJson(res, e, 400); }
      }

      if (pathname === '/api/v1/auth/register' && req.method === 'POST') {
        if (rl.blockedIp(clientIp(req))) return sendJson(res, 429, { ok: false, error: '尝试次数太多，请 10 分钟后再试' });
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = register(dataDir, body);
          rl.noteIp(clientIp(req), true);
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) {
          rl.noteIp(clientIp(req), false);
          return errorJson(res, e);
        }
      }

      if (pathname === '/api/v1/auth/login' && req.method === 'POST') {
        if (rl.blockedIp(clientIp(req))) return sendJson(res, 429, { ok: false, error: '尝试次数太多，请 10 分钟后再试' });
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        const name = String(body.name || '').trim();
        if (rl.blockedAccount(name)) return sendJson(res, 429, { ok: false, error: '尝试次数太多，请 10 分钟后再试' });
        try {
          const r = login(dataDir, body, { ip: clientIp(req), userAgent: String(req.headers['user-agent'] || '') });
          rl.noteIp(clientIp(req), true);
          rl.noteAccount(name, true);
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) {
          rl.noteIp(clientIp(req), false);
          rl.noteAccount(name, false);
          return errorJson(res, e, 401);
        }
      }

      // verify：QuizBook 每次请求调用；无效/被撤销/禁用 401。
      if (pathname === '/api/v1/verify' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        const app = String(body.app || 'quizbook');
        const ctx = resolveAuth(dataDir, body.token, app);
        if (!ctx) return sendJson(res, 401, { ok: false, error: '请先登录' });
        return sendJson(res, 200, { ok: true, user: publicUser(db, ctx.user, app) });
      }

      // ---- 以下需要 Bearer token ----
      // 已登录接口一律以 token 自身携带的 app 为准（auth 应用 token 与 quizbook 应用 token 都可用），
      // 不再套用默认 app=quizbook，否则账号中心前端用 app='auth' 登录后访问 /auth/me、会话、管理接口都会 401。
      const token = bearer(req);
      const ctx = token ? resolveAuth(dataDir, token, null) : null;
      if (!ctx) return sendJson(res, 401, { ok: false, error: '请先登录' });
      ctx.dataDir = dataDir;

      // 初始密码账号：改密前只能看自己是谁、改密码、改账号名、登出、verify、设密码、OAuth 授权流程。
      const allowed = [
        '/api/v1/auth/me', '/api/v1/auth/change-password', '/api/v1/auth/change-name',
        '/api/v1/auth/logout', '/api/v1/verify', '/api/v1/auth/set-password',
        '/api/v1/oauth/status', '/api/v1/oauth/consent', '/api/v1/oauth/authorizations',
      ];
      const oauthRevokePrefix = pathname.startsWith('/api/v1/oauth/authorizations/') && pathname.endsWith('/revoke');
      if (ctx.user.must_change_password && !allowed.includes(pathname) && !oauthRevokePrefix) {
        return sendJson(res, 403, { ok: false, error: '请先修改初始密码', code: 'must_change_password' });
      }

      if (pathname === '/api/v1/auth/me' && req.method === 'GET') {
        return sendJson(res, 200, { ok: true, user: publicUser(db, ctx.user, ctx.app) });
      }

      if (pathname === '/api/v1/auth/change-password' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = changePassword(dataDir, ctx.user, { ...body, app: ctx.app });
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) { return errorJson(res, e); }
      }

      if (pathname === '/api/v1/auth/change-name' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = changeName(dataDir, ctx.user, { ...body, app: ctx.app });
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) { return errorJson(res, e); }
      }

      if (pathname === '/api/v1/auth/logout' && req.method === 'POST') {
        if (ctx.session) revokeSession(db, ctx.session.id);
        return sendJson(res, 200, { ok: true });
      }

      // 已登录态直接设置本地密码（影子账号用）
      if (pathname === '/api/v1/auth/set-password' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = setPassword(dataDir, ctx.user, { ...body, app: ctx.app });
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) { return errorJson(res, e); }
      }

      // OAuth：当前账号对某应用的授权状态
      if (pathname === '/api/v1/oauth/status' && req.method === 'GET') {
        const clientId = url.searchParams.get('client_id') || '';
        try { return sendJson(res, 200, consentStatus(db, ctx.user.id, clientId)); }
        catch (e) { return errorJson(res, e, 400); }
      }

      // OAuth：用户同意授权，签发一次性授权码
      if (pathname === '/api/v1/oauth/consent' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = consent(db, dataDir, ctx, body, {
            ip: clientIp(req), userAgent: String(req.headers['user-agent'] || ''),
          });
          return sendJson(res, 200, r);
        } catch (e) { return errorJson(res, e, 400); }
      }

      // OAuth：当前账号已授权应用列表
      if (pathname === '/api/v1/oauth/authorizations' && req.method === 'GET') {
        return sendJson(res, 200, listAuthorizations(db, ctx.user.id));
      }

      const oauthRevokeMatch = pathname.match(/^\/api\/v1\/oauth\/authorizations\/([A-Za-z0-9_-]+)\/revoke$/);
      if (oauthRevokeMatch && (req.method === 'POST' || req.method === 'DELETE')) {
        try { return sendJson(res, 200, revokeAuthorization(db, ctx.user.id, oauthRevokeMatch[1])); }
        catch (e) { return errorJson(res, e, 404); }
      }

      // 会话：只列自己
      if (pathname === '/api/v1/sessions' && req.method === 'GET') {
        const sessions = listSessions(db, ctx.user.id).map((s) => ({ ...s, current: s.id === (ctx.session && ctx.session.id) }));
        return sendJson(res, 200, { ok: true, sessions });
      }

      const selfRevokeMatch = pathname.match(/^\/api\/v1\/sessions\/([A-Za-z0-9]+)\/revoke$/);
      if (selfRevokeMatch && req.method === 'POST') {
        const sid = selfRevokeMatch[1];
        const session = getSession(db, sid);
        if (!session) return sendJson(res, 404, { ok: false, error: '没有这个会话' });
        const isSelf = session.account_id === ctx.user.id;
        const isGlobalAdmin = ctx.user.global_role === 'admin';
        if (!isSelf && !isGlobalAdmin) return sendJson(res, 403, { ok: false, error: '只能撤销自己的会话' });
        revokeSession(db, sid);
        return sendJson(res, 200, { ok: true });
      }

      // 兼容管理接口（token 对应应用 admin 或 global admin）
      if (pathname === '/api/v1/admin/state' && req.method === 'GET') {
        try { return sendJson(res, 200, { ok: true, ...adminOverview(dataDir, ctx, ctx.app) }); }
        catch (e) { return errorJson(res, e, 500); }
      }

      if (pathname === '/api/v1/admin/role' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = setUserRole(dataDir, ctx, body.userId, body.role, ctx.app);
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) { return errorJson(res, e); }
      }

      if (pathname === '/api/v1/admin/invite' && req.method === 'GET') {
        try {
          if (!isAdminForApp(db, ctx.user, ctx.app)) return sendJson(res, 403, { ok: false, error: '只有管理员能做这个操作' });
          return sendJson(res, 200, { ok: true, invite: getInviteConfig(dataDir) });
        } catch (e) { return errorJson(res, e, 500); }
      }

      if (pathname === '/api/v1/admin/invite' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const invite = updateInvite(dataDir, ctx, body, ctx.app);
          return sendJson(res, 200, { ok: true, invite });
        } catch (e) { return errorJson(res, e); }
      }

      // 全局管理员：全部会话
      if (pathname === '/api/v1/admin/sessions' && req.method === 'GET') {
        if (ctx.user.global_role !== 'admin') return sendJson(res, 403, { ok: false, error: '只有全局管理员能做这个操作' });
        const rows = db.prepare('SELECT * FROM sessions ORDER BY last_seen_at DESC').all();
        const sessions = rows.map((s) => sessionView(db, s));
        return sendJson(res, 200, { ok: true, sessions });
      }

      const adminRevokeMatch = pathname.match(/^\/api\/v1\/admin\/sessions\/([A-Za-z0-9]+)\/revoke$/);
      if (adminRevokeMatch && req.method === 'POST') {
        if (ctx.user.global_role !== 'admin') return sendJson(res, 403, { ok: false, error: '只有全局管理员能做这个操作' });
        const session = getSession(db, adminRevokeMatch[1]);
        if (!session) return sendJson(res, 404, { ok: false, error: '没有这个会话' });
        revokeSession(db, session.id);
        return sendJson(res, 200, { ok: true });
      }

      // 账号中心前端专用（global admin）
      if (pathname === '/api/v1/admin/accounts' && req.method === 'GET') {
        try { return sendJson(res, 200, { ok: true, accounts: listAccounts(dataDir, ctx) }); }
        catch (e) { return errorJson(res, e, 500); }
      }

      const globalRoleMatch = pathname.match(/^\/api\/v1\/admin\/accounts\/([A-Za-z0-9_-]+)\/global-role$/);
      if (globalRoleMatch && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = setGlobalRole(dataDir, ctx, globalRoleMatch[1], body.role);
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) { return errorJson(res, e); }
      }

      if (pathname === '/api/v1/admin/apps' && req.method === 'GET') {
        try { return sendJson(res, 200, { ok: true, apps: listApps(dataDir, ctx) }); }
        catch (e) { return errorJson(res, e, 500); }
      }

      if (pathname === '/api/v1/admin/apps' && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = createApp(dataDir, ctx, body);
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) { return errorJson(res, e); }
      }

      const membersMatch = pathname.match(/^\/api\/v1\/admin\/apps\/([A-Za-z0-9_-]+)\/members$/);
      if (membersMatch && req.method === 'GET') {
        try { return sendJson(res, 200, { ok: true, members: listMembers(dataDir, ctx, membersMatch[1]) }); }
        catch (e) { return errorJson(res, e, 500); }
      }
      if (membersMatch && req.method === 'POST') {
        let body = {};
        try { body = JSON.parse(await readBody(req)) || {}; } catch (e) { return sendJson(res, 400, { ok: false, error: 'bad json' }); }
        try {
          const r = upsertMember(dataDir, ctx, membersMatch[1], body);
          return sendJson(res, 200, { ok: true, ...r });
        } catch (e) { return errorJson(res, e); }
      }

      return sendJson(res, 404, { ok: false, error: 'no route', path: pathname });
    } catch (e) {
      console.error('[auth-center]', e);
      sendJson(res, 500, { ok: false, error: String(e && e.message || e) });
    }
  };

  // 会话视图（含账号名、应用名、在线判定）
  function sessionView(d, s) {
    const lastSeen = Date.parse(s.last_seen_at) || 0;
    const online = !s.revoked_at && Date.now() - lastSeen <= 45 * 1000;
    const app = d.prepare('SELECT name FROM apps WHERE id = ?').get(s.app_id);
    const account = d.prepare('SELECT name FROM users WHERE id = ?').get(s.account_id);
    return {
      id: s.id,
      accountId: s.account_id,
      accountName: account ? account.name : '',
      app: s.app_id,
      appName: app ? app.name : s.app_id,
      deviceName: (s.device_name && s.device_name.trim()) ? s.device_name.trim() : '未知设备',
      grantSource: s.grant_source || 'password',
      ip: s.ip || '',
      online,
      revoked: !!s.revoked_at,
      createdAt: s.created_at || '',
      lastSeenAt: s.last_seen_at || '',
    };
  }

  const server = http.createServer(handler);

  await new Promise((resolve) => server.listen(port, host, resolve));
  const addr = server.address();
  const actualPort = addr && addr.port ? addr.port : port;
  const url = `http://${host}:${actualPort}`;

  const close = () => new Promise((resolve) => {
    server.close(() => { closeAuthDb(dataDir); resolve(); });
  });

  return { server, url, port: actualPort, close };
}

function serveStatic(req, res, pathname) {
  // Caddy handle_path 会去掉 /auth 前缀；/authorize、/auth/authorize 都落到授权页。
  const pageRoutes = ['/', '/index.html', '/authorize', '/auth/authorize'];
  let p = pageRoutes.includes(pathname) ? '/index.html' : pathname;
  p = decodeURIComponent(p);
  if (p.includes('..')) {
    res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' });
    return res.end('bad path');
  }
  const file = path.join(WEB, p);
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) {
    res.writeHead(404, {
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
    });
    return res.end('auth-center web page not found');
  }
  const type = path.extname(file) === '.html' ? 'text/html; charset=utf-8' : 'application/octet-stream';
  res.writeHead(200, { 'Content-Type': type, 'Cache-Control': 'no-store' });
  fs.createReadStream(file).pipe(res);
}

async function main() {
  const port = Number(process.env.AUTH_PORT || 18731);
  const host = String(process.env.AUTH_HOST || '127.0.0.1');
  const dataDir = process.env.AUTH_DATA || process.env.QUIZBOOK_DATA || path.join(ROOT, 'data');
  const { url } = await createAuthServer({ dataDir, host, port });
  console.log(`Auth center: ${url}`);
  console.log(`  data: ${dataDir}`);
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  main().catch((e) => { console.error(e); process.exit(1); });
}
