// OAuth 2.0 授权码 + PKCE(S256)：授权信息查询、用户同意、授权码换 token、授权记录管理。
// 零第三方依赖：crypto / node:sqlite；复用 auth.js 的会话与 token 签发。
import crypto from 'node:crypto';
import { publicUser, signToken, createSession, TOKEN_TTL } from './auth.js';

const CODE_TTL = 5 * 60 * 1000; // 授权码 5 分钟有效
const CHALLENGE_RE = /^[A-Za-z0-9_-]{43,128}$/;
const VERIFIER_RE = /^[A-Za-z0-9._~-]{43,128}$/;

function fail(status, error, code) {
  throw Object.assign(new Error(error), { status, code });
}

export function getEnabledApp(db, appId) {
  return db.prepare('SELECT * FROM apps WHERE id = ? AND enabled = 1').get(String(appId || ''));
}

export function redirectUrisOf(app) {
  return String(app.redirect_uris || '').split(',').map((s) => s.trim()).filter(Boolean);
}

// GET /api/v1/oauth/authorize-info?client_id=&redirect_uri=
export function authorizeInfo(db, { clientId, redirectUri }) {
  if (!clientId) fail(400, '缺少 client_id');
  const app = getEnabledApp(db, clientId);
  if (!app) fail(404, '应用不存在或未启用', 'unknown_client');
  if (!redirectUri) fail(400, '缺少 redirect_uri');
  if (!redirectUrisOf(app).includes(redirectUri)) fail(400, 'redirect_uri 不在应用回调白名单', 'invalid_redirect_uri');
  return { ok: true, client: { id: app.id, name: app.name }, redirectUri, scope: 'profile' };
}

// GET /api/v1/oauth/status?client_id=
export function consentStatus(db, accountId, clientId) {
  const app = getEnabledApp(db, clientId);
  if (!app) fail(404, '应用不存在或未启用', 'unknown_client');
  const row = db.prepare('SELECT * FROM app_authorizations WHERE account_id = ? AND app_id = ?')
    .get(accountId, app.id);
  const authorized = !!(row && !row.revoked_at);
  const u = db.prepare('SELECT id, name FROM users WHERE id = ?').get(accountId);
  return { ok: true, authorized, user: { id: u.id, name: u.name } };
}

// 仅当账号在该应用下还没有记录时补一条 member 成员；已有角色不降级。
function ensureMember(db, accountId, appId) {
  db.prepare(`INSERT INTO app_members(account_id, app_id, role_code, status, created_at)
      VALUES(?, ?, 'member', 'active', ?) ON CONFLICT(account_id, app_id) DO NOTHING`)
    .run(accountId, appId, new Date().toISOString());
}

function upsertAuthorization(db, accountId, appId) {
  const now = new Date().toISOString();
  const row = db.prepare('SELECT created_at FROM app_authorizations WHERE account_id = ? AND app_id = ?')
    .get(accountId, appId);
  if (row) {
    db.prepare('UPDATE app_authorizations SET last_used_at = ?, revoked_at = NULL WHERE account_id = ? AND app_id = ?')
      .run(now, accountId, appId);
  } else {
    db.prepare(`INSERT INTO app_authorizations(account_id, app_id, created_at, last_used_at, revoked_at)
        VALUES(?, ?, ?, ?, NULL)`).run(accountId, appId, now, now);
  }
}

// POST /api/v1/oauth/consent
export function consent(db, dataDir, ctx, body, meta = {}) {
  const clientId = String(body.client_id || '');
  const redirectUri = String(body.redirect_uri || '');
  const state = String(body.state || '');
  const challenge = String(body.code_challenge || '');
  const method = String(body.code_challenge_method || '');
  if (!clientId) fail(400, '缺少 client_id');
  const app = getEnabledApp(db, clientId);
  if (!app) fail(404, '应用不存在或未启用', 'unknown_client');
  if (!redirectUri || !redirectUrisOf(app).includes(redirectUri)) {
    fail(400, 'redirect_uri 不在应用回调白名单', 'invalid_redirect_uri');
  }
  if (state.length < 1 || state.length > 200) fail(400, 'state 长度需在 1–200 字符');
  if (!CHALLENGE_RE.test(challenge)) fail(400, 'code_challenge 需 43–128 位字母数字 -_');
  if (method !== 'S256') fail(400, 'code_challenge_method 必须是 S256');

  upsertAuthorization(db, ctx.user.id, app.id);
  ensureMember(db, ctx.user.id, app.id);

  const now = Date.now();
  const nowIso = new Date(now).toISOString();
  const code = crypto.randomBytes(24).toString('base64url');
  const deviceName = String(
    body.deviceName || (ctx.session && ctx.session.device_name) || meta.deviceName || ''
  ).slice(0, 80);
  db.prepare(`INSERT INTO oauth_codes(code, account_id, app_id, redirect_uri, code_challenge,
      code_challenge_method, scope, device_name, ip, user_agent, created_at, expires_at, used_at)
      VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)`)
    .run(code, ctx.user.id, app.id, redirectUri, challenge, method,
      String(body.scope || 'profile'), deviceName, meta.ip || '', meta.userAgent || '',
      nowIso, new Date(now + CODE_TTL).toISOString());

  const sep = redirectUri.includes('?') ? '&' : '?';
  const redirectUrl = redirectUri + sep + 'code=' + encodeURIComponent(code) +
    '&state=' + encodeURIComponent(state);
  return { ok: true, redirect_url: redirectUrl };
}

// POST /api/v1/oauth/token（公开，不走 Bearer）
export function exchangeToken(db, dataDir, body, meta = {}) {
  if (body.grant_type !== 'authorization_code') fail(400, 'grant_type 必须是 authorization_code', 'unsupported_grant_type');
  const code = String(body.code || '');
  const clientId = String(body.client_id || '');
  const redirectUri = String(body.redirect_uri || '');
  const verifier = String(body.code_verifier || '');
  if (!code) fail(400, '缺少 code');
  const row = db.prepare('SELECT * FROM oauth_codes WHERE code = ?').get(code);
  if (!row || row.used_at || Date.parse(row.expires_at) <= Date.now()) fail(400, '授权码无效或已过期', 'invalid_grant');
  if (row.app_id !== clientId) fail(400, 'client_id 与授权码不匹配', 'invalid_grant');
  if (row.redirect_uri !== redirectUri) fail(400, 'redirect_uri 与授权码不一致', 'invalid_grant');
  if (!VERIFIER_RE.test(verifier)) fail(400, 'code_verifier 需 43–128 位', 'invalid_grant');

  const expect = crypto.createHash('sha256').update(verifier).digest('base64url');
  const a = Buffer.from(expect);
  const b = Buffer.from(row.code_challenge);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) fail(400, 'code_verifier 校验失败', 'invalid_grant');

  const nowIso = new Date().toISOString();
  // 原子占位：仅当未被使用时才能标记 used_at，防重放/并发。
  const upd = db.prepare('UPDATE oauth_codes SET used_at = ? WHERE code = ? AND used_at IS NULL')
    .run(nowIso, code);
  if (upd.changes !== 1) fail(400, '授权码已被使用', 'invalid_grant');

  const user = db.prepare('SELECT * FROM users WHERE id = ?').get(row.account_id);
  if (!user || user.disabled) fail(400, '账号不可用', 'invalid_grant');

  ensureMember(db, user.id, row.app_id);
  upsertAuthorization(db, user.id, row.app_id);

  const session = createSession(db, user, {
    app: row.app_id,
    source: 'oauth',
    deviceName: row.device_name,
    ip: meta.ip || row.ip,
    userAgent: meta.userAgent || row.user_agent,
  });
  const token = signToken(dataDir, {
    uid: user.id, name: user.name, sid: session.id, app: row.app_id, exp: Date.now() + TOKEN_TTL,
  });
  return { ok: true, token, app: row.app_id, user: publicUser(db, user, row.app_id) };
}

// GET /api/v1/oauth/authorizations
export function listAuthorizations(db, accountId) {
  const rows = db.prepare(`SELECT a.app_id, a.created_at, a.last_used_at, ap.name AS app_name
      FROM app_authorizations a LEFT JOIN apps ap ON ap.id = a.app_id
      WHERE a.account_id = ? AND a.revoked_at IS NULL ORDER BY a.last_used_at DESC`).all(accountId);
  return {
    ok: true,
    authorizations: rows.map((r) => ({
      app: r.app_id,
      appName: r.app_name || r.app_id,
      createdAt: r.created_at || '',
      lastUsedAt: r.last_used_at || '',
    })),
  };
}

// POST/DELETE /api/v1/oauth/authorizations/:app/revoke
export function revokeAuthorization(db, accountId, appId) {
  const row = db.prepare('SELECT * FROM app_authorizations WHERE account_id = ? AND app_id = ?')
    .get(accountId, appId);
  if (!row) fail(404, '没有这条授权记录', 'not_found');
  const nowIso = new Date().toISOString();
  db.prepare('UPDATE app_authorizations SET revoked_at = ? WHERE account_id = ? AND app_id = ?')
    .run(nowIso, accountId, appId);
  // 一并撤销该账号通过 OAuth 换出的本应用会话；密码登录会话（source=password）与账号中心会话不受影响。
  db.prepare(`UPDATE sessions SET revoked_at = ? WHERE account_id = ? AND app_id = ?
      AND grant_source = 'oauth' AND revoked_at IS NULL`)
    .run(nowIso, accountId, appId);
  return { ok: true };
}
