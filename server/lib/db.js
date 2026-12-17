// SQLite 存储：单文件 data/quizbook.db，用 Node 内置 node:sqlite，零第三方依赖。
// 只存结构化数据；资料原件、证书、邀请码仍然留在各自文件里。
import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

const SCHEMA_VERSION = 5;
const cache = new Map();

function dbFile(dataDir) {
  return path.join(dataDir, 'quizbook.db');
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
  must_change_password INTEGER NOT NULL DEFAULT 0,
  created_at TEXT
);
CREATE TABLE IF NOT EXISTS invites (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL,
  required INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT
);
CREATE TABLE IF NOT EXISTS banks (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL,
  owner_group TEXT NOT NULL,
  title TEXT,
  subject TEXT,
  version INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT,
  topics TEXT,
  report TEXT
);
CREATE TABLE IF NOT EXISTS bank_questions (
  bank_id TEXT NOT NULL,
  idx INTEGER NOT NULL,
  json TEXT NOT NULL,
  PRIMARY KEY (bank_id, idx)
);
CREATE TABLE IF NOT EXISTS attempts (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  day TEXT,
  at TEXT,
  json TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_attempts_user_day ON attempts(user_id, day);
CREATE TABLE IF NOT EXISTS sync_state (
  user_id TEXT PRIMARY KEY,
  seq INTEGER NOT NULL DEFAULT 0,
  latest_hash TEXT,
  latest_seq INTEGER,
  latest_device_id TEXT,
  latest_device_name TEXT,
  latest_at TEXT,
  latest_json TEXT,
  recent_json TEXT NOT NULL DEFAULT '[]'
);
CREATE TABLE IF NOT EXISTS sync_devices (
  user_id TEXT NOT NULL,
  device_id TEXT NOT NULL,
  name TEXT,
  base_hash TEXT,
  base_seq INTEGER,
  first_seen TEXT,
  last_seen TEXT,
  summary TEXT,
  PRIMARY KEY (user_id, device_id)
);
CREATE TABLE IF NOT EXISTS feedback (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  user_name TEXT,
  category TEXT NOT NULL DEFAULT 'ui',
  page TEXT,
  message TEXT NOT NULL,
  platform TEXT,
  app_version TEXT,
  diagnostics_json TEXT,
  logs TEXT,
  status TEXT NOT NULL DEFAULT 'new',
  root_cause TEXT,
  fix_summary TEXT,
  verification TEXT,
  fixed_version TEXT,
  resolved_at TEXT,
  resolved_by TEXT,
  created_at TEXT,
  updated_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_feedback_created ON feedback(created_at);
CREATE TABLE IF NOT EXISTS feedback_updates (
  id TEXT PRIMARY KEY,
  feedback_id TEXT NOT NULL,
  author_id TEXT,
  author_name TEXT,
  text TEXT NOT NULL,
  created_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_feedback_updates_feedback ON feedback_updates(feedback_id, created_at);
`;

// CREATE TABLE IF NOT EXISTS 不会给已经建好的表补列，老库在这里补齐
function ensureColumn(db, table, column, ddl) {
  const cols = db.prepare('PRAGMA table_info(' + table + ')').all();
  if (cols.some((c) => c.name === column)) return;
  db.exec('ALTER TABLE ' + table + ' ADD COLUMN ' + ddl);
}

export function openDb(dataDir) {
  const file = dbFile(dataDir);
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
  // v2：users 加 role（admin 能打开网页管理面板，member 是普通账号）
  ensureColumn(db, 'users', 'role', "role TEXT NOT NULL DEFAULT 'member'");
  // v3：users 加 must_change_password（初始密码账号登录后必须先改密）
  ensureColumn(db, 'users', 'must_change_password', 'must_change_password INTEGER NOT NULL DEFAULT 0');
  // v5：反馈工单把旧的“已读”归入“处理中”
  db.prepare("UPDATE feedback SET status = 'processing' WHERE status = 'read'").run();
  // v6：反馈工单的结构化修复记录（原因分析 / 修改内容 / 验证 / 修复版本 / 完成时间 / 完成人）
  ensureColumn(db, 'feedback', 'root_cause', 'root_cause TEXT');
  ensureColumn(db, 'feedback', 'fix_summary', 'fix_summary TEXT');
  ensureColumn(db, 'feedback', 'verification', 'verification TEXT');
  ensureColumn(db, 'feedback', 'fixed_version', 'fixed_version TEXT');
  ensureColumn(db, 'feedback', 'resolved_at', 'resolved_at TEXT');
  ensureColumn(db, 'feedback', 'resolved_by', 'resolved_by TEXT');
  setMeta(db, 'schema_version', String(SCHEMA_VERSION));
  cache.set(file, db);
  return db;
}

export function getMeta(db, key) {
  const row = db.prepare('SELECT value FROM meta WHERE key = ?').get(key);
  return row ? row.value : '';
}

export function setMeta(db, key, value) {
  db.prepare('INSERT INTO meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value')
    .run(key, String(value));
}

// 简单事务：回调抛错就回滚，避免半截写入。
export function tx(db, fn) {
  db.exec('BEGIN');
  try {
    const out = fn();
    db.exec('COMMIT');
    return out;
  } catch (e) {
    try { db.exec('ROLLBACK'); } catch (err) {}
    throw e;
  }
}

export function ensureGroup(db, id, name) {
  db.prepare('INSERT INTO groups(id, name) VALUES(?, ?) ON CONFLICT(id) DO UPDATE SET name = excluded.name')
    .run(id, name);
}

export function dbPathOf(dataDir) {
  return dbFile(dataDir);
}
