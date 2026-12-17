// 用户反馈工单：成员提交并查看自己的处理进度，管理员受理、记录修改项并完成。
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { openDb } from './db.js';
import { isAdmin } from './admin.js';

const CATEGORIES = new Set(['ui', 'feature', 'other']);
const STATUSES = new Set(['new', 'processing', 'done']);
const LEGACY_STATUS = { read: 'processing' };
const MAX_MESSAGE = 2000;
const MAX_UPDATE = 1000;
const MAX_LOGS = 512 * 1024;
const MAX_DIAG = 8 * 1024;
const RATE_WINDOW = 10 * 60 * 1000;
const RATE_MAX = 10;
const rate = new Map();

function httpError(message, status) {
  const e = new Error(message);
  e.status = status;
  return e;
}

function requireAdmin(user) {
  if (!isAdmin(user)) throw httpError('只有管理员能做这个操作', 403);
}

function normCategory(v) {
  const c = String(v || 'ui').trim().toLowerCase();
  return CATEGORIES.has(c) ? c : 'ui';
}

function rowStatus(v) {
  const s = String(v || 'new').trim().toLowerCase();
  return LEGACY_STATUS[s] || s;
}

function normStatus(v) {
  const s = String(v || '').trim().toLowerCase();
  if (LEGACY_STATUS[s]) return LEGACY_STATUS[s];
  if (!STATUSES.has(s)) throw httpError('状态只能是 new、processing 或 done', 400);
  return s;
}

function redact(s) {
  return String(s || '')
    .replace(/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, '[已隐藏]')
    .replace(/Bearer\s+[A-Za-z0-9._~-]+/gi, 'Bearer [已隐藏]')
    .replace(/([?&]token=)[^&\s]+/gi, '$1[已隐藏]')
    .replace(/(("?(?:token|accessToken|refreshToken|password|oldPassword|newPassword|inviteCode|secret)"?)\s*[:=]\s*"?)[^",}\s]+/gi, '$1[已隐藏]');
}

function normLogs(logs) {
  let text = '';
  if (Array.isArray(logs)) {
    text = logs.slice(-400).map((x) => (typeof x === 'string' ? x : JSON.stringify(x))).join('\n');
  } else if (typeof logs === 'string') {
    text = logs;
  }
  text = redact(text);
  if (text.length > MAX_LOGS) text = text.slice(-MAX_LOGS);
  return text;
}

function normDiagnostics(diag) {
  let obj = {};
  if (diag && typeof diag === 'object' && !Array.isArray(diag)) {
    const allow = ['page', 'viewport', 'dpr', 'theme', 'userAgent', 'platform', 'language', 'appVersion', 'path', 'online', 'screen'];
    allow.forEach((k) => {
      if (diag[k] !== undefined) obj[k] = diag[k];
    });
  }
  let json = JSON.stringify(obj);
  if (json.length > MAX_DIAG) json = JSON.stringify({ truncated: true, preview: json.slice(0, MAX_DIAG - 80) });
  return json;
}

function feedbackDir(dataDir) {
  const dir = path.join(dataDir, 'feedback');
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

function bundlePath(dataDir, id) {
  return path.join(feedbackDir(dataDir), id + '.json');
}

function writeBundle(dataDir, record) {
  const file = bundlePath(dataDir, record.id);
  const tmp = file + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(record, null, 2), 'utf8');
  fs.renameSync(tmp, file);
}

function checkRate(userId) {
  const key = String(userId || '');
  const now = Date.now();
  const list = (rate.get(key) || []).filter((t) => now - t < RATE_WINDOW);
  if (list.length >= RATE_MAX) throw httpError('提交太频繁了，请稍后再试', 429);
  list.push(now);
  rate.set(key, list);
}

const LIST_COLUMNS = 'f.id, f.user_id, f.user_name, f.category, f.page, f.message, f.platform, f.app_version, f.status, f.created_at, f.updated_at, ' +
  '(SELECT COUNT(*) FROM feedback_updates u WHERE u.feedback_id = f.id) AS update_count';

function publicItem(row) {
  return {
    id: row.id,
    userId: row.user_id,
    userName: row.user_name || '',
    category: row.category || 'ui',
    page: row.page || '',
    message: row.message || '',
    platform: row.platform || '',
    appVersion: row.app_version || '',
    status: rowStatus(row.status),
    updateCount: Number(row.update_count) || 0,
    createdAt: row.created_at || '',
    updatedAt: row.updated_at || '',
  };
}

function updateItem(row) {
  return {
    id: row.id,
    feedbackId: row.feedback_id,
    authorId: row.author_id || '',
    authorName: row.author_name || '',
    text: row.text || '',
    createdAt: row.created_at || '',
  };
}

function readUpdates(db, id) {
  const rows = db.prepare('SELECT * FROM feedback_updates WHERE feedback_id = ? ORDER BY created_at ASC, id ASC').all(String(id || ''));
  return rows.map(updateItem);
}

function detailOf(db, row) {
  const updates = readUpdates(db, row.id);
  const base = publicItem(Object.assign({}, row, { update_count: updates.length }));
  let diagnostics = {};
  try { diagnostics = JSON.parse(row.diagnostics_json || '{}'); } catch (e) {}
  return Object.assign(base, {
    logs: row.logs || '',
    diagnostics,
    updates,
  });
}

function syncBundle(dataDir, db, row) {
  writeBundle(dataDir, detailOf(db, row));
}

export function createFeedback(dataDir, user, body = {}) {
  const message = String(body.message == null ? '' : body.message).trim();
  if (!message) throw httpError('先说说遇到了什么问题', 400);
  if (message.length > MAX_MESSAGE) throw httpError('描述太长了，请控制在 ' + MAX_MESSAGE + ' 字以内', 400);
  checkRate(user.id);
  const now = new Date().toISOString();
  const id = 'fb_' + Date.now().toString(36) + '_' + crypto.randomBytes(3).toString('hex');
  const category = normCategory(body.category);
  const page = redact(String(body.page || '').slice(0, 80));
  const platform = redact(String(body.platform || '').slice(0, 120));
  const appVersion = String(body.appVersion || '').slice(0, 40);
  const diagnostics = normDiagnostics(body.diagnostics || {});
  const logs = normLogs(body.logs || '');
  const db = openDb(dataDir);
  db.prepare('INSERT INTO feedback(id, user_id, user_name, category, page, message, platform, app_version, diagnostics_json, logs, status, created_at, updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)')
    .run(id, user.id, user.name || '', category, page, message, platform, appVersion, diagnostics, logs, 'new', now, now);
  let diagObj = {};
  try { diagObj = JSON.parse(diagnostics); } catch (e) {}
  writeBundle(dataDir, {
    ...publicItem({
      id, user_id: user.id, user_name: user.name || '', category, page, message, platform,
      app_version: appVersion, status: 'new', update_count: 0, created_at: now, updated_at: now,
    }),
    diagnostics: diagObj,
    logs,
    updates: [],
  });
  return { id, createdAt: now };
}

export function listFeedback(dataDir, actor) {
  requireAdmin(actor);
  const db = openDb(dataDir);
  const rows = db.prepare('SELECT ' + LIST_COLUMNS + ' FROM feedback f ORDER BY f.created_at DESC').all();
  const items = rows.map(publicItem);
  return {
    items,
    total: items.length,
    unread: items.filter((x) => x.status === 'new').length,
    processing: items.filter((x) => x.status === 'processing').length,
    done: items.filter((x) => x.status === 'done').length,
  };
}

export function listMyFeedback(dataDir, actor) {
  const db = openDb(dataDir);
  const rows = db.prepare('SELECT ' + LIST_COLUMNS + ' FROM feedback f WHERE f.user_id = ? ORDER BY f.created_at DESC').all(actor.id);
  const items = rows.map(publicItem);
  return {
    items,
    total: items.length,
    open: items.filter((x) => x.status !== 'done').length,
  };
}

export function getFeedback(dataDir, actor, id) {
  requireAdmin(actor);
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM feedback WHERE id = ?').get(String(id || ''));
  if (!row) throw httpError('没有这条反馈', 404);
  return detailOf(db, row);
}

export function getMyFeedback(dataDir, actor, id) {
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM feedback WHERE id = ?').get(String(id || ''));
  if (!row || row.user_id !== actor.id) throw httpError('没有这条反馈', 404);
  return detailOf(db, row);
}

export function setFeedbackStatus(dataDir, actor, id, status) {
  requireAdmin(actor);
  const next = normStatus(status);
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM feedback WHERE id = ?').get(String(id || ''));
  if (!row) throw httpError('没有这条反馈', 404);
  const now = new Date().toISOString();
  db.prepare('UPDATE feedback SET status = ?, updated_at = ? WHERE id = ?').run(next, now, row.id);
  const updatedRow = db.prepare('SELECT * FROM feedback WHERE id = ?').get(row.id);
  syncBundle(dataDir, db, updatedRow);
  return { feedback: detailOf(db, updatedRow) };
}

export function addFeedbackUpdate(dataDir, actor, id, body = {}) {
  requireAdmin(actor);
  const text = String(body.text == null ? '' : body.text).trim();
  if (!text) throw httpError('先写一下修改项', 400);
  if (text.length > MAX_UPDATE) throw httpError('修改项太长了，请控制在 ' + MAX_UPDATE + ' 字以内', 400);
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM feedback WHERE id = ?').get(String(id || ''));
  if (!row) throw httpError('没有这条反馈', 404);
  const now = new Date().toISOString();
  const updateId = 'fu_' + Date.now().toString(36) + '_' + crypto.randomBytes(3).toString('hex');
  db.prepare('INSERT INTO feedback_updates(id, feedback_id, author_id, author_name, text, created_at) VALUES(?,?,?,?,?,?)')
    .run(updateId, row.id, actor.id || '', actor.name || '', text, now);
  const current = rowStatus(row.status);
  const next = current === 'new' ? 'processing' : current;
  db.prepare('UPDATE feedback SET status = ?, updated_at = ? WHERE id = ?').run(next, now, row.id);
  const updatedRow = db.prepare('SELECT * FROM feedback WHERE id = ?').get(row.id);
  syncBundle(dataDir, db, updatedRow);
  const update = updateItem(db.prepare('SELECT * FROM feedback_updates WHERE id = ?').get(updateId));
  return { update, feedback: detailOf(db, updatedRow) };
}