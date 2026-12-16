// 账号体系：账号 + 密码（旧版 6 位 PIN 账号仍可登录）；账号数据存 SQLite。
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { openDb, ensureGroup, tx } from './db.js';

const TOKEN_TTL = 30 * 24 * 60 * 60 * 1000;
const GROUP_ID = 'g1';
const GROUP_NAME = '我的圈子';

function secretPath(dataDir) { return path.join(dataDir, 'auth-secret'); }
function invitePath(dataDir) { return path.join(dataDir, 'invite.txt'); }

function ensureData(dataDir) {
  fs.mkdirSync(dataDir, { recursive: true });
}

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

function base64url(buf) { return Buffer.from(buf).toString('base64url'); }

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

function safeEqualHex(a, b) {
  const ba = Buffer.from(String(a), 'hex');
  const bb = Buffer.from(String(b), 'hex');
  return ba.length === bb.length && crypto.timingSafeEqual(ba, bb);
}

function dataError(message) {
  const e = new Error(message);
  e.status = 500;
  return e;
}

function publicUser(row, groupName) {
  return {
    id: row.id,
    name: row.name,
    groupId: row.group_id || GROUP_ID,
    groupName: groupName || GROUP_NAME,
    role: row.role || 'member',   // admin 能打开「我的 → 管理」，改角色和邀请码；member 只是普通账号
    mustChangePassword: !!row.must_change_password,   // 初始密码账号：改完密码前不能访问业务接口
  };
}

const INVITE_ID = 'default';

function inviteRow(db) {
  return db.prepare('SELECT code, required FROM invites WHERE id = ?').get(INVITE_ID);
}

// 邀请码放 invites 表：required=1 时注册必须填，0 时随便注册。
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
  db.prepare('INSERT INTO invites(id, code, required, updated_at) VALUES(?,?,?,?) ON CONFLICT(id) DO NOTHING')
    .run(INVITE_ID, code.toUpperCase(), 1, new Date().toISOString());
  return inviteRow(db);
}

export function getInviteConfig(dataDir) {
  const db = openDb(dataDir);
  const row = ensureInvite(dataDir, db);
  return { code: row.code, required: !!row.required };
}

// 邀请码统一大写、只留字母数字：抄在群里、念出来都不容易错。
// HTTP（管理面板）和 CLI（tools/admin.mjs）改码都走这里，规则只写一份。
export function normalizeInviteCode(raw) {
  const code = String(raw == null ? '' : raw).trim().toUpperCase();
  if (!code) throw Object.assign(new Error('邀请码不能为空'), { status: 400 });
  if (!/^[A-Z0-9]{4,32}$/.test(code)) {
    throw Object.assign(new Error('邀请码只能 4–32 位字母或数字'), { status: 400 });
  }
  return code;
}

export function setInviteConfig(dataDir, patch = {}) {
  const db = openDb(dataDir);
  const row = ensureInvite(dataDir, db);
  const code = patch.code != null ? normalizeInviteCode(patch.code) : row.code;
  const required = patch.required != null ? (patch.required ? 1 : 0) : row.required;
  db.prepare('UPDATE invites SET code = ?, required = ?, updated_at = ? WHERE id = ?')
    .run(code, required, new Date().toISOString(), INVITE_ID);
  return { code, required: !!required };
}

export function accountStatus(dataDir) {
  const db = openDb(dataDir);
  let total = 0;
  try {
    total = Number(db.prepare('SELECT COUNT(*) AS n FROM users').get().n) || 0;
  } catch (e) {
    throw dataError('账号库读取失败：' + e.message);
  }
  const g = db.prepare('SELECT name FROM groups WHERE id = ?').get(GROUP_ID);
  return {
    needsSetup: total === 0,
    groupId: GROUP_ID,
    groupName: (g && g.name) || GROUP_NAME,
    inviteRequired: getInviteConfig(dataDir).required,
  };
}

export function register(dataDir, body = {}) {
  const name = String(body.name || '').trim();
  const password = String(body.password || '');
  checkName(name);
  checkPassword(password);
  const db = openDb(dataDir);
  ensureGroup(db, GROUP_ID, GROUP_NAME);
  // 不再对“第一个账号”特殊放行：是否要邀请码只看 invites.required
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
  const maxNo = db.prepare('SELECT id FROM users').all()
    .reduce((n, u) => Math.max(n, Number(String(u.id).replace(/^u/, '')) || 0), 0);
  const id = 'u' + (maxNo + 1);
  // 注册一律是普通成员，不对第一个账号特殊处理；
  // 管理员由现有管理员在「我的 → 管理」里提升，或用 tools/admin.mjs role <账号> admin。
  const salt = crypto.randomBytes(16).toString('hex');
  const now = new Date().toISOString();
  tx(db, () => {
    db.prepare('INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash, role, created_at) VALUES(?,?,?,?,?,?,?,?,?,?)')
      .run(id, GROUP_ID, name, lower, salt, hashSecret(password, salt), null, null, 'member', now);
  });
  const token = signToken(dataDir, { uid: id, name, gid: GROUP_ID, exp: Date.now() + TOKEN_TTL });
  return { token, user: publicUser({ id, name, group_id: GROUP_ID, role: 'member' }, GROUP_NAME) };
}

export function login(dataDir, body = {}) {
  const name = String(body.name || '').trim();
  const password = String(body.password != null ? body.password : body.pin || '');
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM users WHERE name_lower = ?').get(name.toLowerCase());
  let ok = false;
  if (row && row.pass_hash && row.pass_salt) {
    ok = safeEqualHex(hashSecret(password, row.pass_salt), row.pass_hash);
  } else if (row && row.pin_hash && row.pin_salt && /^\d{6}$/.test(password)) {
    // 旧版 6 位 PIN 账号仍可登录，不需要迁移
    ok = safeEqualHex(hashSecret(password, row.pin_salt), row.pin_hash);
  }
  if (!ok) {
    throw Object.assign(new Error('账号或密码不正确'), { status: 401 });
  }
  const g = db.prepare('SELECT name FROM groups WHERE id = ?').get(row.group_id || GROUP_ID);
  const token = signToken(dataDir, { uid: row.id, name: row.name, gid: row.group_id || GROUP_ID, exp: Date.now() + TOKEN_TTL });
  return { token, user: publicUser(row, g && g.name) };
}

export function authenticate(dataDir, token) {
  const payload = verifyToken(dataDir, token);
  if (!payload) return null;
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM users WHERE id = ?').get(payload.uid);
  if (!row) return null;
  const g = db.prepare('SELECT name FROM groups WHERE id = ?').get(row.group_id || GROUP_ID);
  return publicUser(row, g && g.name);
}

// 校验一个账号当前的密码：新式密码账号走 pass_hash，旧 6 位 PIN 账号走 pin_hash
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

// CLI 用：直接建一个初始密码的管理员账号，第一次登录必须改密。
// 初始密码允许比注册规则弱（比如 12345678），因为马上就会强制改掉。
export function createAdminAccount(dataDir, name, password) {
  const n = String(name || '').trim();
  const pw = String(password || '');
  checkName(n);
  if (pw.length < 6 || pw.length > 64) {
    throw Object.assign(new Error('初始密码需要 6–64 位'), { status: 400 });
  }
  const db = openDb(dataDir);
  ensureGroup(db, GROUP_ID, GROUP_NAME);
  const lower = n.toLowerCase();
  if (db.prepare('SELECT id FROM users WHERE name_lower = ?').get(lower)) {
    throw Object.assign(new Error('这个账号已经存在: ' + n), { status: 409 });
  }
  const maxNo = db.prepare('SELECT id FROM users').all()
    .reduce((m, u) => Math.max(m, Number(String(u.id).replace(/^u/, '')) || 0), 0);
  const id = 'u' + (maxNo + 1);
  const salt = crypto.randomBytes(16).toString('hex');
  const now = new Date().toISOString();
  db.prepare('INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash, role, must_change_password, created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)')
    .run(id, GROUP_ID, n, lower, salt, hashSecret(pw, salt), null, null, 'admin', 1, now);
  return { id, name: n, role: 'admin', mustChangePassword: true };
}

// 所有登录用户都能改自己的密码；改完清掉强制改密标记
export function changePassword(dataDir, user, body = {}) {
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM users WHERE id = ?').get(user.id);
  if (!row) throw Object.assign(new Error('账号不存在'), { status: 404 });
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
  const g = db.prepare('SELECT name FROM groups WHERE id = ?').get(fresh.group_id || GROUP_ID);
  return { user: publicUser(fresh, g && g.name) };
}

// 改自己的账号名：需要输入当前密码确认；改名后 token 仍有效（token 只认 uid）
export function changeName(dataDir, user, body = {}) {
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM users WHERE id = ?').get(user.id);
  if (!row) throw Object.assign(new Error('账号不存在'), { status: 404 });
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
  const g = db.prepare('SELECT name FROM groups WHERE id = ?').get(fresh.group_id || GROUP_ID);
  return { user: publicUser(fresh, g && g.name) };
}
