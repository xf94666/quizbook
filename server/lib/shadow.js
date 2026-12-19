// 影子账号：统一账号（auth-center）在本机 quizbook.db 里的映射。
// 统一账号首次接入时，在本地 users 表插一行无本地密码的影子用户，并记录
// auth_uid ↔ local_uid 映射；之后同一统一账号复用同一映射，不再重复加后缀。
// 只操作 quizbook.db，不写 auth.db。
import { openDb } from './db.js';

const MAX_NAME_LEN = 20;

function slugName(name) {
  return String(name == null ? '' : name).replace(/[^A-Za-z0-9_-]/g, '_').slice(0, MAX_NAME_LEN);
}

function randomSuffix() {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  let out = '';
  const rand = (typeof crypto !== 'undefined' && crypto.getRandomValues)
    ? crypto.getRandomValues(new Uint8Array(4))
    : Array.from({ length: 4 }, () => Math.floor(Math.random() * 256));
  for (let i = 0; i < 4; i++) out += chars[rand[i] % chars.length];
  return out;
}

function nameTaken(db, localName) {
  const row = db.prepare('SELECT id FROM users WHERE name_lower = ? LIMIT 1').get(String(localName).toLowerCase());
  return !!row;
}

function resolveName(db, base) {
  const slug = slugName(base) || 'shadow';
  if (!nameTaken(db, slug)) return slug;
  for (let i = 2; i <= 99; i++) {
    const suffix = '_' + i;
    const cand = slug.slice(0, MAX_NAME_LEN - suffix.length) + suffix;
    if (!nameTaken(db, cand)) return cand;
  }
  // 极端冲突：随机后缀兜底
  for (let tries = 0; tries < 20; tries++) {
    const cand = slug.slice(0, MAX_NAME_LEN - 5) + '_' + randomSuffix();
    if (!nameTaken(db, cand)) return cand;
  }
  return slug + '_' + Date.now().toString(36);
}

function ensureShadowTable(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS shadow_accounts (
    auth_uid TEXT PRIMARY KEY,
    local_uid TEXT NOT NULL UNIQUE,
    local_name TEXT NOT NULL,
    local_password_set INTEGER NOT NULL DEFAULT 0,
    created_at TEXT,
    updated_at TEXT
  )`);
}

// 查找映射（供 set-local-password 等路由判断当前用户是否影子账号）。
// 返回 { authUid, localUid, localName, localPasswordSet } 或 null。
export function findShadowAccount(dataDir, authUid) {
  const db = openDb(dataDir);
  ensureShadowTable(db);
  const row = db.prepare('SELECT auth_uid, local_uid, local_name, local_password_set FROM shadow_accounts WHERE auth_uid = ?')
    .get(String(authUid));
  if (!row) return null;
  return {
    authUid: row.auth_uid,
    localUid: row.local_uid,
    localName: row.local_name,
    localPasswordSet: !!row.local_password_set,
  };
}

// 标记影子账号已设置本地密码。
export function markShadowPasswordSet(dataDir, authUid) {
  const db = openDb(dataDir);
  ensureShadowTable(db);
  db.prepare('UPDATE shadow_accounts SET local_password_set = 1, updated_at = ? WHERE auth_uid = ?')
    .run(new Date().toISOString(), String(authUid));
}

// 按 authUser（{id, name, ...}）确保影子账号存在。
// 返回 { authUid, localUid, localName, isNew, localPasswordSet }。
export function ensureShadowAccount(dataDir, authUser) {
  const db = openDb(dataDir);
  ensureShadowTable(db);
  const authUid = String(authUser.id);

  const existing = db.prepare('SELECT local_uid, local_name, local_password_set FROM shadow_accounts WHERE auth_uid = ?')
    .get(authUid);
  if (existing) {
    db.prepare('UPDATE shadow_accounts SET updated_at = ? WHERE auth_uid = ?')
      .run(new Date().toISOString(), authUid);
    return {
      authUid,
      localUid: existing.local_uid,
      localName: existing.local_name,
      isNew: false,
      localPasswordSet: !!existing.local_password_set,
    };
  }

  // 本地用户行：先保证圈子存在
  db.prepare('INSERT INTO groups(id, name) VALUES(?, ?) ON CONFLICT(id) DO NOTHING').run('g1', '我的圈子');

  // local_uid = 's' + auth id；极端冲突加随机后缀
  let localUid = 's' + authUid;
  let suffix = '';
  while (db.prepare('SELECT 1 FROM users WHERE id = ?').get(localUid + suffix)) {
    suffix = randomSuffix();
  }
  localUid = localUid + suffix;

  const localName = resolveName(db, authUser.name);
  const now = new Date().toISOString();
  db.prepare(`INSERT INTO users
    (id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash, role, must_change_password, created_at)
    VALUES(?,?,?,?,?,?,?,?,?,?,?)`)
    .run(localUid, 'g1', localName, localName.toLowerCase(), null, null, null, null, 'member', 0, now);

  db.prepare(`INSERT INTO shadow_accounts
    (auth_uid, local_uid, local_name, local_password_set, created_at, updated_at)
    VALUES(?,?,?,?,?,?)`)
    .run(authUid, localUid, localName, 0, now, now);

  return { authUid, localUid, localName, isNew: true, localPasswordSet: false };
}
