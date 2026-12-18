// 管理员操作：账号列表、角色调整、邀请码、账号中心前端的账号/应用/成员管理。
import crypto from 'node:crypto';
import { openAuthDb } from './db.js';
import { getInviteConfig, setInviteConfig, isAdminForApp, publicUser, GROUP_ID } from './auth.js';

const ROLE_ADMIN = 'admin';
const ROLE_MEMBER = 'member';

function httpError(message, status) {
  const e = new Error(message);
  e.status = status;
  return e;
}

function requireAdmin(ctx, app) {
  if (!ctx || !isAdminForApp(openAuthDb(ctx.dataDir), ctx.user, app)) {
    throw httpError('只有管理员能做这个操作', 403);
  }
}

function requireGlobalAdmin(ctx) {
  if (!ctx || ctx.user.global_role !== 'admin') {
    throw httpError('只有全局管理员能做这个操作', 403);
  }
}

function normRole(role) {
  const r = String(role || '').trim().toLowerCase();
  if (r !== ROLE_ADMIN && r !== ROLE_MEMBER) throw httpError('角色只能是 admin 或 member', 400);
  return r;
}

function adminCount(db) {
  return Number(db.prepare(`SELECT COUNT(*) AS n FROM app_members WHERE app_id = 'quizbook' AND role_code = 'admin' AND status = 'active'`).get().n) || 0;
}

// 兼容旧 QuizBook 管理面板：不含 banks/sync，由 QuizBook 合并。
export function adminOverview(dataDir, ctx, app) {
  const db = openAuthDb(dataDir);
  requireAdmin(ctx, app);
  const rows = db.prepare('SELECT id, name, role, must_change_password, created_at FROM users ORDER BY id').all();
  const users = rows.map((r) => {
    const member = db.prepare("SELECT role_code FROM app_members WHERE account_id = ? AND app_id = 'quizbook' AND status = 'active'").get(r.id);
    const role = member ? member.role_code : (r.role === ROLE_ADMIN ? ROLE_ADMIN : ROLE_MEMBER);
    return {
      id: r.id,
      name: r.name,
      role,
      mustChangePassword: !!r.must_change_password,
      createdAt: r.created_at || '',
      isSelf: r.id === ctx.user.id,
    };
  });
  return {
    me: { id: ctx.user.id, name: ctx.user.name, role: ROLE_ADMIN },
    users,
    admins: users.filter((u) => u.role === ROLE_ADMIN).length,
    invite: getInviteConfig(dataDir),
  };
}

export function setUserRole(dataDir, ctx, userId, role, app) {
  const db = openAuthDb(dataDir);
  requireAdmin(ctx, app);
  const next = normRole(role);
  const target = db.prepare('SELECT id, name, role FROM users WHERE id = ?').get(String(userId || ''));
  if (!target) throw httpError('没有这个账号', 404);
  const curMember = db.prepare("SELECT role_code FROM app_members WHERE account_id = ? AND app_id = 'quizbook' AND status = 'active'").get(target.id);
  const cur = curMember ? curMember.role_code : (target.role === ROLE_ADMIN ? ROLE_ADMIN : ROLE_MEMBER);
  if (cur === next) return { user: { id: target.id, name: target.name, role: next }, changed: false };
  if (target.id === ctx.user.id) throw httpError('不能改自己的角色；先让别人当管理员', 400);
  if (cur === ROLE_ADMIN && adminCount(db) <= 1) throw httpError('至少要留一个管理员', 400);
  db.prepare('UPDATE users SET role = ? WHERE id = ?').run(next, target.id);
  db.prepare(`INSERT INTO app_members(account_id, app_id, role_code, status, created_at) VALUES(?,?,?,?,?)
      ON CONFLICT(account_id, app_id) DO UPDATE SET role_code = excluded.role_code, status = 'active'`)
    .run(target.id, 'quizbook', next, 'active', new Date().toISOString());
  return { user: { id: target.id, name: target.name, role: next }, changed: true };
}

export function newInviteCode() {
  return crypto.randomBytes(3).toString('hex').toUpperCase();
}

// patch: {code} / {required} / {regenerate: true}，可组合；校验在 setInviteConfig 里统一做。
export function updateInvite(dataDir, ctx, patch = {}, app) {
  const db = openAuthDb(dataDir);
  requireAdmin(ctx, app);
  const next = {};
  if (patch.code != null) next.code = String(patch.code);
  if (patch.required != null) next.required = !!patch.required;
  if (patch.regenerate === true || patch.regenerate === 'true') next.code = newInviteCode();
  if (!Object.keys(next).length) throw httpError('没有要改的内容', 400);
  return setInviteConfig(dataDir, next);
}

// ---- 账号中心前端专用（global admin）----

export function listAccounts(dataDir, ctx) {
  const db = openAuthDb(dataDir);
  requireGlobalAdmin(ctx);
  const rows = db.prepare('SELECT * FROM users ORDER BY created_at, id').all();
  return rows.map((u) => {
    const members = db.prepare('SELECT app_id, role_code, status FROM app_members WHERE account_id = ?').all(u.id);
    return {
      id: u.id,
      name: u.name,
      globalRole: u.global_role === 'admin' ? 'admin' : 'user',
      disabled: !!u.disabled,
      webLoginEnabled: !!u.web_login_enabled,
      mustChangePassword: !!u.must_change_password,
      createdAt: u.created_at || '',
      apps: members.map((m) => ({ app: m.app_id, role: m.role_code, status: m.status })),
    };
  });
}

export function setGlobalRole(dataDir, ctx, accountId, role) {
  const db = openAuthDb(dataDir);
  requireGlobalAdmin(ctx);
  const r = String(role || '').trim().toLowerCase();
  if (r !== 'admin' && r !== 'user') throw httpError('角色只能是 admin 或 user', 400);
  const target = db.prepare('SELECT id, name FROM users WHERE id = ?').get(String(accountId || ''));
  if (!target) throw httpError('没有这个账号', 404);
  if (r !== 'admin' && target.id === ctx.user.id) throw httpError('不能取消自己的全局管理员', 400);
  db.prepare('UPDATE users SET global_role = ? WHERE id = ?').run(r, target.id);
  return { id: target.id, name: target.name, globalRole: r };
}

export function listApps(dataDir, ctx) {
  const db = openAuthDb(dataDir);
  requireGlobalAdmin(ctx);
  const apps = db.prepare('SELECT * FROM apps ORDER BY id').all();
  return apps.map((a) => {
    const roles = db.prepare('SELECT code, name FROM app_roles WHERE app_id = ?').all(a.id);
    const permissions = db.prepare('SELECT code, name FROM app_permissions WHERE app_id = ?').all(a.id);
    const memberCount = Number(db.prepare('SELECT COUNT(*) AS n FROM app_members WHERE app_id = ?').get(a.id).n) || 0;
    return { id: a.id, name: a.name, enabled: !!a.enabled, memberCount, roles, permissions };
  });
}

export function createApp(dataDir, ctx, body = {}) {
  const db = openAuthDb(dataDir);
  requireGlobalAdmin(ctx);
  const id = String(body.id || '').trim();
  const name = String(body.name || '').trim();
  if (!/^[a-z0-9_-]{2,32}$/.test(id)) throw httpError('应用 ID 只能 2–32 位小写字母、数字、下划线、连字符', 400);
  if (!name) throw httpError('应用名称不能为空', 400);
  if (db.prepare('SELECT id FROM apps WHERE id = ?').get(id)) throw httpError('这个应用已经存在', 409);
  db.prepare('INSERT INTO apps(id, name, enabled, created_at) VALUES(?,?,1,?)').run(id, name, new Date().toISOString());
  db.prepare('INSERT INTO app_roles(app_id, code, name) VALUES(?,?,?)').run(id, 'admin', '管理员');
  db.prepare('INSERT INTO app_roles(app_id, code, name) VALUES(?,?,?)').run(id, 'member', '成员');
  return { id, name };
}

export function listMembers(dataDir, ctx, appId) {
  const db = openAuthDb(dataDir);
  requireGlobalAdmin(ctx);
  const app = db.prepare('SELECT * FROM apps WHERE id = ?').get(appId);
  if (!app) throw httpError('没有这个应用', 404);
  const rows = db.prepare('SELECT m.account_id, m.role_code, m.status, u.name FROM app_members m JOIN users u ON u.id = m.account_id WHERE m.app_id = ? ORDER BY u.name').all(appId);
  return rows.map((m) => ({ accountId: m.account_id, name: m.name, role: m.role_code, status: m.status }));
}

export function upsertMember(dataDir, ctx, appId, body = {}) {
  const db = openAuthDb(dataDir);
  requireGlobalAdmin(ctx);
  const app = db.prepare('SELECT * FROM apps WHERE id = ?').get(appId);
  if (!app) throw httpError('没有这个应用', 404);
  const accountId = String(body.accountId || '').trim();
  const role = String(body.role || '').trim();
  const account = db.prepare('SELECT id, name FROM users WHERE id = ?').get(accountId);
  if (!account) throw httpError('没有这个账号', 404);
  const roleRow = db.prepare('SELECT code FROM app_roles WHERE app_id = ? AND code = ?').get(appId, role);
  if (!roleRow) throw httpError('角色只能是该应用下的已有角色', 400);
  db.prepare(`INSERT INTO app_members(account_id, app_id, role_code, status, created_at) VALUES(?,?,?,?,?)
      ON CONFLICT(account_id, app_id) DO UPDATE SET role_code = excluded.role_code, status = 'active'`)
    .run(accountId, appId, role, 'active', new Date().toISOString());
  return { accountId, name: account.name, role };
}

export { publicUser, GROUP_ID };
