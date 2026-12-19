// 账号中心核心：账号密码、签名 token、会话、邀请码、改密改名。
// 零第三方依赖：crypto / node:sqlite。
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { openAuthDb, getMeta, setMeta } from './db.js';

const TOKEN_TTL = 30 * 24 * 60 * 60 * 1000;
const SESSION_IDLE = 30 * 24 * 60 * 60 * 1000;
const GROUP_ID = 'g1';
const GROUP_NAME = '我的圈子';
const INVITE_ID = 'default';

function secretPath(dataDir) { return path.join(dataDir, 'auth-secret'); }
function invitePath(dataDir) { return path.join(dataDir, 'invite.txt'); }

function ensureData(dataDir) { fs.mkdirSync(dataDir, { recursive: true }); }

// 签名密钥留在文件里，不和业务库放一起：数据库被拷走也签不出 token。
function readSecret(dataDir) {
  ensureData(dataDir);
  try {
    const s = fs.readFileSync(secretPath(dataDir), 'utf8').trim();
    if (s.length >= 32) return s;
  } catch (e) {}
  const s = crypto.randomBytes(32).toString('hex');
  fs.writeFileSync(secretPath(dataDir), s, { mode: 0o600 });
  return s;
}

const base64url = (buf) => Buffer.from(buf).toString('base64url');

function signToken(dataDir, payload) {
  const body = base64url(JSON.stringify(payload));
  const sig = crypto.createHmac('sha256', readSecret(dataDir)).update(body).digest('base64url');
  return body + '.' + sig;
}

function verifyToken(dataDir, token) {
  const parts = String(token || '').split('.');
  if (parts.length !== 2) return null;
  const [body, sig] = parts;
  const expect = crypto.createHmac('sha256', readSecret(dataDir)).update(body).digest('base64url');
  const a = Buffer.from(sig);
  const b = Buffer.from(expect);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  let payload;
  try { payload = JSON.parse(Buffer.from(body, 'base64url').toString('utf8')); } catch (e) { return null; }
  if (!payload || !payload.uid || Number(payload.exp || 0) < Date.now()) return null;
  return payload;
}

function hashSecret(secret, salt) {
  return crypto.scryptSync(String(secret), salt, 32).toString('hex');
}

function safeEqualHex(a, b) {
  const ba = Buffer.from(String(a), 'hex');
  const bb = Buffer.from(String(b), 'hex');
  return ba.length === bb.length && crypto.timingSafeEqual(ba, bb);
}

// 账号：3–20 位，字母开头，只允许字母、数字、下划线、连字符
const NAME_RE = /^[A-Za-z][A-Za-z0-9_-]{2,19}$/;

function checkName(name) {
  if (!NAME_RE.test(name)) {
    throw Object.assign(new Error('账号需要 3–20 位，字母开头，只能用字母、数字、下划线、连字符'), { status: 400 });
  }
}

// 密码：8–64 位可打印英文符号，必须同时包含字母和数字
function checkPassword(pw) {
  if (pw.length < 8 || pw.length > 64) {
    throw Object.assign(new Error('密码需要 8–64 位'), { status: 400 });
  }
  if (!/^[\x21-\x7E]+$/.test(pw)) {
    throw Object.assign(new Error('密码只能用字母、数字和英文符号，不能有空格或中文'), { status: 400 });
  }
  if (!/[A-Za-z]/.test(pw) || !/[0-9]/.test(pw)) {
    throw Object.assign(new Error('密码要同时包含字母和数字'), { status: 400 });
  }
}

function passwordMatches(row, raw) {
  if (!row) return false;
  const pw = String(raw == null ? '' : raw);
  if (row.pass_hash && row.pass_salt) {
    return safeEqualHex(hashSecret(pw, row.pass_salt), row.pass_hash);
  }
  if (row.pin_hash && row.pin_salt && /^\d{6}$/.test(pw)) {
    return safeEqualHex(hashSecret(pw, row.pin_salt), row.pin_hash);
  }
  return false;
}

function ensureGroup(db) {
  db.prepare('INSERT INTO groups(id, name) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET name = excluded.name')
    .run(GROUP_ID, GROUP_NAME);
}

function inviteRow(db) {
  return db.prepare('SELECT code, required FROM invites WHERE id = ?').get(INVITE_ID);
}

// 首次启动依次用 QUIZBOOK_INVITE、旧版 data/invite.txt、随机码播种。
function ensureInvite(dataDir, db) {
  const row = inviteRow(db);
  if (row) return row;
  let code = String(process.env.QUIZBOOK_INVITE || '').trim();
  if (!code) {
    ensureData(dataDir);
    try { code = fs.readFileSync(invitePath(dataDir), 'utf8').trim(); } catch (e) {}
  }
  if (!code) code = crypto.randomBytes(3).toString('hex');
  db.prepare('INSERT INTO invites(id, code, required, expires_at, updated_at) VALUES(?,?,?,?,?)')
    .run(INVITE_ID, code.toUpperCase(), 1, null, new Date().toISOString());
  return inviteRow(db);
}

export function getInviteConfig(dataDir) {
  const db = openAuthDb(dataDir);
  const row = ensureInvite(dataDir, db);
  return { code: row.code, required: !!row.required };
}

// 邀请码统一大写、只留字母数字：抄在群里、念出来都不容易错。
export function normalizeInviteCode(raw) {
  const code = String(raw == null ? '' : raw).trim().toUpperCase();
  if (!code) throw Object.assign(new Error('邀请码不能为空'), { status: 400 });
  if (!/^[A-Z0-9]{4,32}$/.test(code)) {
    throw Object.assign(new Error('邀请码只能 4–32 位字母或数字'), { status: 400 });
  }
  return code;
}

export function setInviteConfig(dataDir, patch = {}) {
  const db = openAuthDb(dataDir);
  const row = ensureInvite(dataDir, db);
  const code = patch.code != null ? normalizeInviteCode(patch.code) : row.code;
  const required = patch.required != null ? (patch.required ? 1 : 0) : row.required;
  db.prepare('UPDATE invites SET code = ?, required = ?, updated_at = ? WHERE id = ?')
    .run(code, required, new Date().toISOString(), INVITE_ID);
  return { code, required: !!required };
}

export function accountStatus(dataDir) {
  const db = openAuthDb(dataDir);
  const total = Number(db.prepare('SELECT COUNT(*) AS n FROM users').get().n) || 0;
  const g = db.prepare('SELECT name FROM groups WHERE id = ?').get(GROUP_ID);
  return {
    needsSetup: total === 0,
    groupId: GROUP_ID,
    groupName: (g && g.name) || GROUP_NAME,
    inviteRequired: getInviteConfig(dataDir).required,
  };
}

// 取账号在某应用下的角色：app='auth' 返回全局角色；否则查 app_members，兜底 users.role（quizbook）。
export function appRoleFor(db, row, app) {
  if (app === 'auth') return row.global_role === 'admin' ? 'admin' : 'user';
  const m = db.prepare('SELECT role_code FROM app_members WHERE account_id = ? AND app_id = ? AND status = ?')
    .get(row.id, app || 'quizbook', 'active');
  if (m) return m.role_code;
  if ((app || 'quizbook') === 'quizbook') return row.role === 'admin' ? 'admin' : 'member';
  return 'member';
}

export function publicUser(db, row, app) {
  const g = db.prepare('SELECT name FROM groups WHERE id = ?').get(row.group_id || GROUP_ID);
  return {
    id: row.id,
    name: row.name,
    groupId: row.group_id || GROUP_ID,
    groupName: (g && g.name) || GROUP_NAME,
    role: appRoleFor(db, row, app),
    mustChangePassword: !!row.must_change_password,
    globalRole: row.global_role === 'admin' ? 'admin' : 'user',
  };
}

function nextUserId(db) {
  const maxNo = db.prepare('SELECT id FROM users').all()
    .reduce((n, u) => Math.max(n, Number(String(u.id).replace(/^u/, '')) || 0), 0);
  return 'u' + (maxNo + 1);
}

export function register(dataDir, body = {}) {
  const name = String(body.name || '').trim();
  const password = String(body.password || '');
  checkName(name);
  checkPassword(password);
  const db = openAuthDb(dataDir);
  ensureGroup(db);
  const inviteCfg = getInviteConfig(dataDir);
  if (inviteCfg.required) {
    const invite = String(body.invite || '').trim().toUpperCase();
    if (!invite || invite !== inviteCfg.code) {
      throw Object.assign(new Error('群组邀请码不正确'), { status: 403 });
    }
  }
  const lower = name.toLowerCase();
  if (db.prepare('SELECT id FROM users WHERE name_lower = ?').get(lower)) {
    throw Object.assign(new Error('这个名字已经存在'), { status: 409 });
  }
  const id = nextUserId(db);
  const salt = crypto.randomBytes(16).toString('hex');
  const now = new Date().toISOString();
  db.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash,
      role, global_role, disabled, web_login_enabled, must_change_password, created_at)
    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)`)
    .run(id, GROUP_ID, name, lower, salt, hashSecret(password, salt), null, null,
      'member', 'user', 0, 1, 0, now);
  db.prepare('INSERT INTO app_members(account_id, app_id, role_code, status, created_at) VALUES(?,?,?,?,?)')
    .run(id, 'quizbook', 'member', 'active', now);
  const app = String(body.app || 'quizbook');
  const row = db.prepare('SELECT * FROM users WHERE id = ?').get(id);
  // issueToken === false：仅建账号，不创建设备会话、不签发 token（账号中心页面注册即此模式）。
  if (body.issueToken === false) {
    return { user: publicUser(db, row, app) };
  }
  const session = createSession(db, row, { app, source: 'password', deviceName: body.deviceName, ip: body.ip, userAgent: body.userAgent });
  const token = signToken(dataDir, { uid: id, name, sid: session.id, app, exp: Date.now() + TOKEN_TTL });
  return { token, user: publicUser(db, row, app) };
}

export function login(dataDir, body = {}, meta = {}) {
  const name = String(body.name || '').trim();
  const password = String(body.password != null ? body.password : body.pin || '');
  const app = String(body.app || 'quizbook');
  const db = openAuthDb(dataDir);
  const row = db.prepare('SELECT * FROM users WHERE name_lower = ?').get(name.toLowerCase());
  let ok = false;
  if (row && row.pass_hash && row.pass_salt) {
    ok = safeEqualHex(hashSecret(password, row.pass_salt), row.pass_hash);
  } else if (row && row.pin_hash && row.pin_salt && /^\d{6}$/.test(password)) {
    ok = safeEqualHex(hashSecret(password, row.pin_salt), row.pin_hash);
  }
  if (!ok) {
    throw Object.assign(new Error('账号或密码不正确'), { status: 401 });
  }
  if (row.disabled) {
    throw Object.assign(new Error('账号已被禁用'), { status: 403 });
  }
  // web_login_enabled=0 的账号（如 pusher）拒绝账号中心前端登录；app!='auth' 的机器/API 登录允许。
  if (app === 'auth' && !row.web_login_enabled) {
    throw Object.assign(new Error('该账号不允许网页登录，请使用 API 方式登录'), { status: 403 });
  }
  const session = createSession(db, row, {
    app,
    source: 'password',
    deviceName: body.deviceName || meta.deviceName,
    ip: meta.ip,
    userAgent: meta.userAgent,
  });
  const token = signToken(dataDir, { uid: row.id, name: row.name, sid: session.id, app, exp: Date.now() + TOKEN_TTL });
  return { token, user: publicUser(db, row, app) };
}

function createSession(db, row, { app, source, deviceName, ip, userAgent }) {
  const sid = crypto.randomBytes(16).toString('hex');
  const now = Date.now();
  const nowIso = new Date(now).toISOString();
  // 空设备名兜底为“未知设备”，避免会话列表出现空白设备名。
  const name = String(deviceName || '').trim();
  const deviceNameStored = name ? name.slice(0, 80) : '未知设备';
  db.prepare(`INSERT INTO sessions(id, account_id, app_id, device_name, user_agent, ip, scope, grant_source,
      created_at, last_seen_at, expires_at, revoked_at)
    VALUES(?,?,?,?,?,?,?,?,?,?,?,NULL)`)
    .run(sid, row.id, app, deviceNameStored, String(userAgent || '').slice(0, 200),
      String(ip || '').slice(0, 80), null, source || 'password',
      nowIso, nowIso, new Date(now + SESSION_IDLE).toISOString());
  return { id: sid };
}

function touchSession(db, session) {
  const now = Date.now();
  db.prepare('UPDATE sessions SET last_seen_at = ?, expires_at = ? WHERE id = ?')
    .run(new Date(now).toISOString(), new Date(now + SESSION_IDLE).toISOString(), session.id);
}

// 解析 Bearer token：签名/过期/会话未撤销/归属一致/账号未禁用；app 必须严格匹配。
// 旧无 sid/app 的 token 一律判 null；不再允许 global admin 跨应用 verify。
export function resolveAuth(dataDir, token, app) {
  const payload = verifyToken(dataDir, token);
  if (!payload || !payload.uid || !payload.sid || !payload.app) return null;
  if (app && payload.app !== app) return null;
  const db = openAuthDb(dataDir);
  const row = db.prepare('SELECT * FROM users WHERE id = ?').get(payload.uid);
  if (!row || row.disabled) return null;
  const session = db.prepare('SELECT * FROM sessions WHERE id = ?').get(payload.sid);
  if (!session || session.revoked_at) return null;
  if (session.account_id !== payload.uid || session.app_id !== payload.app) return null;
  const lastSeen = Date.parse(session.last_seen_at) || 0;
  if (Date.now() - lastSeen > SESSION_IDLE) return null;
  touchSession(db, session);
  return { user: row, payload, session, app: payload.app };
}

export function authenticate(dataDir, token, app) {
  const ctx = resolveAuth(dataDir, token, app);
  if (!ctx) return null;
  return publicUser(openAuthDb(dataDir), ctx.user, app || ctx.app);
}

// 校验一个账号当前的密码：新式密码账号走 pass_hash，旧 6 位 PIN 账号走 pin_hash
function requireRow(db, id) {
  const row = db.prepare('SELECT * FROM users WHERE id = ?').get(id);
  if (!row) throw Object.assign(new Error('账号不存在'), { status: 404 });
  return row;
}

export function changePassword(dataDir, user, body = {}) {
  const db = openAuthDb(dataDir);
  const row = requireRow(db, user.id);
  const oldPw = String(body.oldPassword != null ? body.oldPassword : '');
  const newPw = String(body.newPassword != null ? body.newPassword : '');
  if (!passwordMatches(row, oldPw)) {
    throw Object.assign(new Error('当前密码不正确'), { status: 400 });
  }
  checkPassword(newPw);
  if (newPw === oldPw) {
    throw Object.assign(new Error('新密码不能和当前密码一样'), { status: 400 });
  }
  const salt = crypto.randomBytes(16).toString('hex');
  db.prepare('UPDATE users SET pass_salt = ?, pass_hash = ?, pin_salt = NULL, pin_hash = NULL, must_change_password = 0 WHERE id = ?')
    .run(salt, hashSecret(newPw, salt), row.id);
  const fresh = db.prepare('SELECT * FROM users WHERE id = ?').get(row.id);
  return { user: publicUser(db, fresh, body.app || 'quizbook') };
}

// 影子账号在已登录态下直接设置本地密码：不校验旧密码，重置 pin 与强制改密标记。
export function setPassword(dataDir, user, body = {}) {
  const db = openAuthDb(dataDir);
  const row = requireRow(db, user.id);
  const newPw = String(body.newPassword != null ? body.newPassword : '');
  checkPassword(newPw);
  const salt = crypto.randomBytes(16).toString('hex');
  db.prepare('UPDATE users SET pass_salt = ?, pass_hash = ?, pin_salt = NULL, pin_hash = NULL, must_change_password = 0 WHERE id = ?')
    .run(salt, hashSecret(newPw, salt), row.id);
  const fresh = db.prepare('SELECT * FROM users WHERE id = ?').get(row.id);
  return { user: publicUser(db, fresh, body.app || 'quizbook') };
}

export function changeName(dataDir, user, body = {}) {
  const db = openAuthDb(dataDir);
  const row = requireRow(db, user.id);
  const name = String(body.name || '').trim();
  const pw = String(body.password != null ? body.password : '');
  if (!passwordMatches(row, pw)) {
    throw Object.assign(new Error('当前密码不正确'), { status: 400 });
  }
  checkName(name);
  if (name === row.name) {
    throw Object.assign(new Error('新账号和当前账号一样'), { status: 400 });
  }
  const lower = name.toLowerCase();
  const other = db.prepare('SELECT id FROM users WHERE name_lower = ?').get(lower);
  if (other && other.id !== row.id) {
    throw Object.assign(new Error('这个名字已经存在'), { status: 409 });
  }
  db.prepare('UPDATE users SET name = ?, name_lower = ? WHERE id = ?').run(name, lower, row.id);
  const fresh = db.prepare('SELECT * FROM users WHERE id = ?').get(row.id);
  return { user: publicUser(db, fresh, body.app || 'quizbook') };
}

// CLI 用：直接建一个初始密码的管理员账号，第一次登录必须改密。
export function createAdminAccount(dataDir, name, password) {
  const n = String(name || '').trim();
  const pw = String(password || '');
  checkName(n);
  if (pw.length < 6 || pw.length > 64) {
    throw Object.assign(new Error('初始密码需要 6–64 位'), { status: 400 });
  }
  const db = openAuthDb(dataDir);
  ensureGroup(db);
  const lower = n.toLowerCase();
  if (db.prepare('SELECT id FROM users WHERE name_lower = ?').get(lower)) {
    throw Object.assign(new Error('这个账号已经存在: ' + n), { status: 409 });
  }
  const id = nextUserId(db);
  const salt = crypto.randomBytes(16).toString('hex');
  const now = new Date().toISOString();
  db.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash,
      role, global_role, disabled, web_login_enabled, must_change_password, created_at)
    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)`)
    .run(id, GROUP_ID, n, lower, salt, hashSecret(pw, salt), null, null,
      'admin', 'admin', 0, 1, 1, now);
  db.prepare('INSERT INTO app_members(account_id, app_id, role_code, status, created_at) VALUES(?,?,?,?,?)')
    .run(id, 'quizbook', 'admin', 'active', now);
  return { id, name: n, role: 'admin', mustChangePassword: true };
}

// CLI 用：按账号名设 quizbook 应用角色，同时同步 users.role 与 app_members；找不到抛错。
export function setRoleByName(dataDir, name, role) {
  const r = String(role || '').trim().toLowerCase();
  if (r !== 'admin' && r !== 'member') {
    throw Object.assign(new Error('角色只能是 admin 或 member'), { status: 400 });
  }
  const db = openAuthDb(dataDir);
  const row = db.prepare('SELECT * FROM users WHERE name_lower = ?').get(String(name || '').trim().toLowerCase());
  if (!row) throw new Error('没有这个账号: ' + name);
  db.prepare('UPDATE users SET role = ?, global_role = ? WHERE id = ?')
    .run(r, r === 'admin' ? 'admin' : row.global_role, row.id);
  db.prepare(`INSERT INTO app_members(account_id, app_id, role_code, status, created_at) VALUES(?,?,?,?,?)
      ON CONFLICT(account_id, app_id) DO UPDATE SET role_code = excluded.role_code, status = 'active'`)
    .run(row.id, 'quizbook', r, 'active', new Date().toISOString());
  return { id: row.id, role: r };
}

// ---- 会话 ----

export function listSessions(db, accountId) {
  const rows = db.prepare('SELECT * FROM sessions WHERE account_id = ? ORDER BY last_seen_at DESC').all(accountId);
  return rows.map((s) => sessionView(db, s));
}

function sessionView(db, s) {
  const lastSeen = Date.parse(s.last_seen_at) || 0;
  const online = !s.revoked_at && Date.now() - lastSeen <= 45 * 1000;
  const app = db.prepare('SELECT name FROM apps WHERE id = ?').get(s.app_id);
  const account = db.prepare('SELECT name FROM users WHERE id = ?').get(s.account_id);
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

export function getSession(db, sid) {
  return db.prepare('SELECT * FROM sessions WHERE id = ?').get(sid);
}

export function revokeSession(db, sid) {
  db.prepare('UPDATE sessions SET revoked_at = ? WHERE id = ? AND revoked_at IS NULL')
    .run(new Date().toISOString(), sid);
}

// ---- 鉴权辅助 ----

export function isAdminForApp(db, row, app) {
  if (row.global_role === 'admin') return true;
  const m = db.prepare('SELECT role_code FROM app_members WHERE account_id = ? AND app_id = ? AND status = ?')
    .get(row.id, app || 'quizbook', 'active');
  return !!(m && m.role_code === 'admin');
}

export {
  TOKEN_TTL, SESSION_IDLE, GROUP_ID, GROUP_NAME, getMeta, setMeta,
  signToken, createSession,
};
