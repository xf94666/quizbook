// 管理员操作：账号列表、角色调整、群组邀请码。
// 只认 users.role = 'admin' 的账号；每次都现读数据库，改完角色下一次请求就生效。
// CLI（tools/admin.mjs）直接改库、不走这里，留作“管理员都进不去”时的后门。
import crypto from 'node:crypto';
import { openDb } from './db.js';
import { getInviteConfig, setInviteConfig } from './auth.js';

const ROLE_ADMIN = 'admin';
const ROLE_MEMBER = 'member';

function httpError(message, status) {
  const e = new Error(message);
  e.status = status;
  return e;
}

export function isAdmin(user) {
  return !!(user && user.role === ROLE_ADMIN);
}

function requireAdmin(user) {
  if (!isAdmin(user)) throw httpError('只有管理员能做这个操作', 403);
}

function normRole(role) {
  const r = String(role || '').trim().toLowerCase();
  if (r !== ROLE_ADMIN && r !== ROLE_MEMBER) throw httpError('角色只能是 admin 或 member', 400);
  return r;
}

function adminCount(db) {
  return Number(db.prepare("SELECT COUNT(*) AS n FROM users WHERE role = 'admin'").get().n) || 0;
}

// 圈子就几十个账号，不做分页；只返回面板要用的字段，不带密码哈希。
export function adminOverview(dataDir, actor) {
  requireAdmin(actor);
  const db = openDb(dataDir);
  const rows = db.prepare('SELECT id, name, role, must_change_password, created_at FROM users ORDER BY id').all();
  const banks = new Map(db.prepare('SELECT owner_id, COUNT(*) AS n FROM banks GROUP BY owner_id').all()
    .map((r) => [r.owner_id, Number(r.n) || 0]));
  const syncs = new Map(db.prepare('SELECT user_id, seq, latest_at FROM sync_state').all()
    .map((r) => [r.user_id, r]));
  const users = rows.map((r) => {
    const s = syncs.get(r.id);
    return {
      id: r.id,
      name: r.name,
      role: r.role === ROLE_ADMIN ? ROLE_ADMIN : ROLE_MEMBER,
      mustChangePassword: !!r.must_change_password,
      createdAt: r.created_at || '',
      banks: banks.get(r.id) || 0,
      seq: s ? Number(s.seq) || 0 : 0,
      lastSyncAt: (s && s.latest_at) || '',
      isSelf: r.id === actor.id,
    };
  });
  return {
    me: { id: actor.id, name: actor.name, role: ROLE_ADMIN },
    users: users,
    admins: users.filter((u) => u.role === ROLE_ADMIN).length,
    invite: getInviteConfig(dataDir),
  };
}

export function setUserRole(dataDir, actor, userId, role) {
  requireAdmin(actor);
  const next = normRole(role);
  const db = openDb(dataDir);
  const target = db.prepare('SELECT id, name, role FROM users WHERE id = ?').get(String(userId || ''));
  if (!target) throw httpError('没有这个账号', 404);
  const cur = target.role === ROLE_ADMIN ? ROLE_ADMIN : ROLE_MEMBER;
  if (cur === next) return { user: { id: target.id, name: target.name, role: next }, changed: false };
  if (target.id === actor.id) throw httpError('不能改自己的角色；先让别人当管理员', 400);
  if (cur === ROLE_ADMIN && adminCount(db) <= 1) throw httpError('至少要留一个管理员', 400);
  db.prepare('UPDATE users SET role = ? WHERE id = ?').run(next, target.id);
  return { user: { id: target.id, name: target.name, role: next }, changed: true };
}

export function newInviteCode() {
  return crypto.randomBytes(3).toString('hex').toUpperCase();
}

// patch: { code } / { required } / { regenerate: true }，可组合；校验在 setInviteConfig 里统一做。
export function updateInvite(dataDir, actor, patch = {}) {
  requireAdmin(actor);
  const next = {};
  if (patch.code != null) next.code = String(patch.code);
  if (patch.required != null) next.required = !!patch.required;
  if (patch.regenerate === true || patch.regenerate === 'true') next.code = newInviteCode();
  if (!Object.keys(next).length) throw httpError('没有要改的内容', 400);
  return setInviteConfig(dataDir, next);
}