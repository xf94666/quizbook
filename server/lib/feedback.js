// 用户反馈工单：成员提交并查看自己的处理进度，管理员受理、记录修改项并完成。
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { openDb } from './db.js';

// 应用角色：role=admin 即管理员（quizbook 应用角色，由 auth-center 判定）。
function isAdmin(user) {
  return !!(user && user.role === 'admin');
}

const CATEGORIES = new Set(['ui', 'feature', 'other']);
const STATUSES = new Set(['new', 'processing', 'done']);
const LEGACY_STATUS = { read: 'processing' };
const MAX_MESSAGE = 2000;
const MAX_UPDATE = 1000;
const MAX_ROOT_CAUSE = 2000;
const MAX_FIX_SUMMARY = 2000;
const MAX_VERIFICATION = 1000;
const MAX_FIXED_VERSION = 40;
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

// 列表筛选：status 兼容 read、all/空；非法值不作为筛选条件。
function normFilterStatus(v) {
  const s = String(v || '').trim().toLowerCase();
  if (!s || s === 'all') return '';
  if (LEGACY_STATUS[s]) return LEGACY_STATUS[s];
  return STATUSES.has(s) ? s : '';
}

// LIKE 通配符转义，避免关键词里的 % / _ 被当成占位符。
function escapeLike(s) {
  return String(s || '').replace(/[\\%_]/g, (c) => '\\' + c);
}

function buildFilter(opts) {
  const clauses = [];
  const params = [];
  const status = normFilterStatus(opts.status);
  if (status) { clauses.push('f.status = ?'); params.push(status); }
  const category = String(opts.category || '').trim().toLowerCase();
  if (category) { clauses.push('f.category = ?'); params.push(category); }
  const q = String(opts.q == null ? '' : opts.q).trim();
  if (q) {
    const like = '%' + escapeLike(q) + '%';
    const fields = ['f.message', 'f.root_cause', 'f.fix_summary', 'f.verification', 'f.fixed_version', 'f.id', 'f.user_name', 'f.page'];
    const ors = fields.map((col) => {
      params.push(like);
      return 'LOWER(' + col + ') LIKE LOWER(?) ESCAPE \'\\\'';
    });
    params.push(like);
    ors.push('EXISTS (SELECT 1 FROM feedback_updates u WHERE u.feedback_id = f.id AND LOWER(u.text) LIKE LOWER(?) ESCAPE \'\\\')');
    clauses.push('(' + ors.join(' OR ') + ')');
  }
  return { where: clauses.length ? clauses.join(' AND ') : '', params };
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

const LIST_COLUMNS = 'f.id, f.user_id, f.user_name, f.category, f.page, f.message, f.platform, f.app_version, f.status, ' +
  'f.root_cause, f.fix_summary, f.verification, f.fixed_version, f.resolved_at, f.resolved_by, ' +
  'f.created_at, f.updated_at, ' +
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
    rootCause: row.root_cause || '',
    fixSummary: row.fix_summary || '',
    verification: row.verification || '',
    fixedVersion: row.fixed_version || '',
    resolvedAt: row.resolved_at || '',
    resolvedBy: row.resolved_by || '',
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

export function listFeedback(dataDir, actor, opts = {}) {
  requireAdmin(actor);
  const db = openDb(dataDir);
  const filter = buildFilter(opts);
  // 计数永远按全表统计，供管理页展示各状态数量；total 只反映筛选后的条数。
  const allRows = db.prepare('SELECT ' + LIST_COLUMNS + ' FROM feedback f').all();
  const counts = {
    unread: allRows.filter((x) => rowStatus(x.status) === 'new').length,
    processing: allRows.filter((x) => rowStatus(x.status) === 'processing').length,
    done: allRows.filter((x) => rowStatus(x.status) === 'done').length,
  };
  const rows = filter.where
    ? db.prepare('SELECT ' + LIST_COLUMNS + ' FROM feedback f WHERE ' + filter.where + ' ORDER BY f.created_at DESC').all(...filter.params)
    : allRows;
  const items = rows.map(publicItem);
  return { items, total: items.length, ...counts };
}

// 历史搜索：只看已完成工单（可被 opts.status 覆盖），供管理页检索修复记录。
export function listFeedbackHistory(dataDir, actor, opts = {}) {
  requireAdmin(actor);
  const status = normFilterStatus(opts.status || 'done');
  return listFeedback(dataDir, actor, { status, q: opts.q, category: opts.category });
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

export function setFeedbackStatus(dataDir, actor, id, body) {
  requireAdmin(actor);
  // 兼容旧调用：第四个参数可以是状态字符串，也可以是 { status, rootCause, ... } 对象。
  let patch = {};
  if (typeof body === 'string') patch = { status: body };
  else if (body && typeof body === 'object') patch = body;
  const next = normStatus(patch.status);
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM feedback WHERE id = ?').get(String(id || ''));
  if (!row) throw httpError('没有这条反馈', 404);

  const rootCause = String(patch.rootCause == null ? '' : patch.rootCause).trim();
  const fixSummary = String(patch.fixSummary == null ? '' : patch.fixSummary).trim();
  const verification = String(patch.verification == null ? '' : patch.verification).trim();
  const fixedVersion = String(patch.fixedVersion == null ? '' : patch.fixedVersion).trim();
  if (rootCause.length > MAX_ROOT_CAUSE) throw httpError('原因分析太长了，请控制在 ' + MAX_ROOT_CAUSE + ' 字以内', 400);
  if (fixSummary.length > MAX_FIX_SUMMARY) throw httpError('修改内容太长了，请控制在 ' + MAX_FIX_SUMMARY + ' 字以内', 400);
  if (verification.length > MAX_VERIFICATION) throw httpError('验证记录太长了，请控制在 ' + MAX_VERIFICATION + ' 字以内', 400);
  if (fixedVersion.length > MAX_FIXED_VERSION) throw httpError('修复版本太长了，请控制在 ' + MAX_FIXED_VERSION + ' 字以内', 400);

  // 未传字段时回退到库里已有的总结，支持对已完成工单再次编辑总结。
  const cause = rootCause || (row.root_cause || '');
  const fix = fixSummary || (row.fix_summary || '');
  const verify = verification || (row.verification || '');
  const version = fixedVersion || (row.fixed_version || '');
  if (next === 'done') {
    if (!cause) throw httpError('完成工单前请填写原因分析', 400);
    if (!fix) throw httpError('完成工单前请填写修改内容', 400);
  }
  const now = new Date().toISOString();
  const resolvedBy = actor.name || actor.id || '';
  if (next === 'done') {
    db.prepare('UPDATE feedback SET status = ?, root_cause = ?, fix_summary = ?, verification = ?, fixed_version = ?, resolved_at = ?, resolved_by = ?, updated_at = ? WHERE id = ?')
      .run(next, cause, fix, verify, version, now, resolvedBy, now, row.id);
  } else {
    // 非完成状态不要求总结，也不清除已有总结与完成记录。
    db.prepare('UPDATE feedback SET status = ?, root_cause = ?, fix_summary = ?, verification = ?, fixed_version = ?, updated_at = ? WHERE id = ?')
      .run(next, cause, fix, verify, version, now, row.id);
  }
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