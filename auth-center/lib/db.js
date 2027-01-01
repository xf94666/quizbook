// 账号中心独立 SQLite：data/auth.db，内置 node:sqlite，零第三方依赖。
// 首次打开时从同目录旧版 slipbook.db 迁移 users/groups/invites（只迁一次）。
import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

const cache = new Map();

export function authDbPath(dataDir) {
  return path.join(dataDir, 'auth.db');
}

const SCHEMA = `
CREATE TABLE IF NOT EXISTS meta (
  key TEXT PRIMARY KEY,
  value TEXT
);
CREATE TABLE IF NOT EXISTS groups (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  group_id TEXT NOT NULL,
  name TEXT NOT NULL,
  name_lower TEXT NOT NULL UNIQUE,
  pass_salt TEXT,
  pass_hash TEXT,
  pin_salt TEXT,
  pin_hash TEXT,
  role TEXT NOT NULL DEFAULT 'member',
  global_role TEXT NOT NULL DEFAULT 'user',
  disabled INTEGER NOT NULL DEFAULT 0,
  web_login_enabled INTEGER NOT NULL DEFAULT 1,
  must_change_password INTEGER NOT NULL DEFAULT 0,
  created_at TEXT
);
CREATE TABLE IF NOT EXISTS invites (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL,
  required INTEGER NOT NULL DEFAULT 1,
  expires_at TEXT,
  updated_at TEXT
);
CREATE TABLE IF NOT EXISTS apps (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  enabled INTEGER NOT NULL DEFAULT 1,
  created_at TEXT
);
CREATE TABLE IF NOT EXISTS app_roles (
  app_id TEXT NOT NULL,
  code TEXT NOT NULL,
  name TEXT,
  PRIMARY KEY (app_id, code)
);
CREATE TABLE IF NOT EXISTS app_permissions (
  app_id TEXT NOT NULL,
  code TEXT NOT NULL,
  name TEXT,
  PRIMARY KEY (app_id, code)
);
CREATE TABLE IF NOT EXISTS app_role_permissions (
  app_id TEXT NOT NULL,
  role_code TEXT NOT NULL,
  permission_code TEXT NOT NULL,
  PRIMARY KEY (app_id, role_code, permission_code)
);
CREATE TABLE IF NOT EXISTS app_members (
  account_id TEXT NOT NULL,
  app_id TEXT NOT NULL,
  role_code TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TEXT,
  PRIMARY KEY (account_id, app_id)
);
CREATE TABLE IF NOT EXISTS sessions (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  app_id TEXT NOT NULL,
  device_name TEXT,
  user_agent TEXT,
  ip TEXT,
  scope TEXT,
  grant_source TEXT NOT NULL DEFAULT 'password',
  created_at TEXT,
  last_seen_at TEXT,
  expires_at TEXT,
  revoked_at TEXT
);
CREATE TABLE IF NOT EXISTS oauth_codes (
  code TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  app_id TEXT NOT NULL,
  redirect_uri TEXT NOT NULL,
  code_challenge TEXT NOT NULL,
  code_challenge_method TEXT NOT NULL,
  scope TEXT,
  device_name TEXT,
  ip TEXT,
  user_agent TEXT,
  created_at TEXT,
  expires_at TEXT,
  used_at TEXT
);
CREATE TABLE IF NOT EXISTS app_authorizations (
  account_id TEXT NOT NULL,
  app_id TEXT NOT NULL,
  created_at TEXT,
  last_used_at TEXT,
  revoked_at TEXT,
  PRIMARY KEY (account_id, app_id)
);
`;

function ensureColumn(db, table, column, ddl) {
  const cols = db.prepare('PRAGMA table_info(' + table + ')').all();
  if (cols.some((c) => c.name === column)) return;
  db.exec('ALTER TABLE ' + table + ' ADD COLUMN ' + ddl);
}

export function getMeta(db, key) {
  const row = db.prepare('SELECT value FROM meta WHERE key = ?').get(key);
  return row ? row.value : '';
}

export function setMeta(db, key, value) {
  db.prepare('INSERT INTO meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value')
    .run(key, String(value));
}

// 种子应用：slipbook（admin/member；slipbook:use / slipbook:manage），auth（admin/user）。
function seedApps(db) {
  const now = new Date().toISOString();
  const apps = [
    { id: 'slipbook', name: 'SlipBook', redirectUris: 'slipbook://auth/callback',
      roles: [['admin', '管理员'], ['member', '成员']],
      permissions: [['slipbook:use', '使用 SlipBook'], ['slipbook:manage', '管理 SlipBook']],
      rolePerms: { admin: ['slipbook:use', 'slipbook:manage'], member: ['slipbook:use'] } },
    { id: 'auth', name: '账号中心', redirectUris: '',
      roles: [['admin', '全局管理员'], ['user', '用户']],
      permissions: [], rolePerms: {} },
  ];
  for (const app of apps) {
    db.prepare('INSERT INTO apps(id, name, enabled, created_at, redirect_uris) VALUES(?,?,1,?,?) ON CONFLICT(id) DO NOTHING')
      .run(app.id, app.name, now, app.redirectUris);
    // 已有行兜底补上 redirect_uris
    db.prepare('UPDATE apps SET redirect_uris = ? WHERE id = ?').run(app.redirectUris, app.id);
    for (const [code, name] of app.roles) {
      db.prepare('INSERT INTO app_roles(app_id, code, name) VALUES(?,?,?) ON CONFLICT(app_id, code) DO NOTHING')
        .run(app.id, code, name);
    }
    for (const [code, name] of app.permissions) {
      db.prepare('INSERT INTO app_permissions(app_id, code, name) VALUES(?,?,?) ON CONFLICT(app_id, code) DO NOTHING')
        .run(app.id, code, name);
    }
    for (const [role, perms] of Object.entries(app.rolePerms)) {
      for (const p of perms) {
        db.prepare('INSERT OR IGNORE INTO app_role_permissions(app_id, role_code, permission_code) VALUES(?,?,?)')
          .run(app.id, role, p);
      }
    }
  }
}

function tableExists(db, name) {
  return !!db.prepare("SELECT name FROM sqlite_master WHERE type='table' AND name=?").get(name);
}

// 从旧版 slipbook.db 迁移 users/groups/invites；保留原字符串 ID（u1…）。
// users.role='admin' 同时写 global_role='admin' 与 app_members(slipbook,'admin')，其余写 member。
function migrateFromLegacy(db, dataDir) {
  if (getMeta(db, 'migrated_from_slipbook') === '1') return { users: 0, skipped: true };
  const legacy = path.join(dataDir, 'slipbook.db');
  if (!fs.existsSync(legacy)) return { users: 0, skipped: true };
  let old;
  try {
    old = new DatabaseSync(legacy, { readOnly: true });
  } catch (e) {
    return { users: 0, skipped: true };
  }
  try {
    if (!tableExists(old, 'users')) return { users: 0, skipped: true };
    const count = Number(old.prepare('SELECT COUNT(*) AS n FROM users').get().n) || 0;
    if (!count) return { users: 0, skipped: true };

    const groups = old.prepare('SELECT * FROM groups').all();
    for (const g of groups) {
      db.prepare('INSERT INTO groups(id, name) VALUES(?,?) ON CONFLICT(id) DO NOTHING').run(g.id, g.name);
    }
    const invites = old.prepare('SELECT * FROM invites').all();
    for (const iv of invites) {
      db.prepare('INSERT INTO invites(id, code, required, expires_at, updated_at) VALUES(?,?,?,?,?) ON CONFLICT(id) DO NOTHING')
        .run(iv.id, iv.code, iv.required == null ? 1 : iv.required, iv.expires_at || null, iv.updated_at || null);
    }
    const users = old.prepare('SELECT * FROM users').all();
    const now = new Date().toISOString();
    for (const u of users) {
      const isAdmin = u.role === 'admin';
      db.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash,
          role, global_role, disabled, web_login_enabled, must_change_password, created_at)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)`)
        .run(u.id, u.group_id || 'g1', u.name, u.name_lower, u.pass_salt || null, u.pass_hash || null,
          u.pin_salt || null, u.pin_hash || null, isAdmin ? 'admin' : 'member',
          isAdmin ? 'admin' : 'user', 0, 1, u.must_change_password ? 1 : 0, u.created_at || now);
      db.prepare('INSERT INTO app_members(account_id, app_id, role_code, status, created_at) VALUES(?,?,?,?,?)')
        .run(u.id, 'slipbook', isAdmin ? 'admin' : 'member', 'active', now);
    }
    setMeta(db, 'migrated_from_slipbook', '1');
    return { users: count, skipped: false };
  } finally {
    try { old.close(); } catch (e) {}
  }
}

export function openAuthDb(dataDir) {
  const file = authDbPath(dataDir);
  const hit = cache.get(file);
  if (hit) return hit;
  fs.mkdirSync(dataDir, { recursive: true });
  const db = new DatabaseSync(file);
  db.exec('PRAGMA journal_mode = WAL');
  db.exec('PRAGMA synchronous = NORMAL');
  db.exec('PRAGMA busy_timeout = 5000');
  db.exec('PRAGMA foreign_keys = ON');
  db.exec('PRAGMA cache_size = -8000');
  db.exec(SCHEMA);
  // 兼容老库补列（本库是新拆出来的，主要给未来迁移兜底）
  ensureColumn(db, 'users', 'global_role', "global_role TEXT NOT NULL DEFAULT 'user'");
  ensureColumn(db, 'users', 'disabled', 'disabled INTEGER NOT NULL DEFAULT 0');
  ensureColumn(db, 'users', 'web_login_enabled', 'web_login_enabled INTEGER NOT NULL DEFAULT 1');
  ensureColumn(db, 'apps', 'redirect_uris', 'redirect_uris TEXT');
  ensureColumn(db, 'sessions', 'grant_source', "grant_source TEXT NOT NULL DEFAULT 'password'");
  seedApps(db);
  migrateFromLegacy(db, dataDir);
  cache.set(file, db);
  return db;
}

export function closeAuthDb(dataDir) {
  const file = authDbPath(dataDir);
  const db = cache.get(file);
  if (db) { try { db.close(); } catch (e) {} cache.delete(file); }
}
