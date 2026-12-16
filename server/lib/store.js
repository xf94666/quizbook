// 题库与练习记录：存 SQLite（banks / bank_questions / attempts），不再按目录散落 JSON。
import fs from 'node:fs';
import { openDb, tx } from './db.js';

export function ensureDir(p) {
  fs.mkdirSync(p, { recursive: true });
}

function parseJson(s, fallback) {
  try { return JSON.parse(s); } catch (e) { return fallback; }
}

function metaOf(row) {
  return {
    schema: 'qbank/1',
    id: row.id,
    title: row.title,
    subject: row.subject || '',
    ownerId: row.owner_id,
    ownerGroup: row.owner_group,
    version: Number(row.version) || 1,
    updatedAt: row.updated_at,
    topics: parseJson(row.topics, []),
    report: parseJson(row.report, null),
  };
}

export function listBanks(dataDir, opt = {}) {
  const db = openDb(dataDir);
  const userId = String(opt.userId || '');
  const rows = userId
    ? db.prepare('SELECT * FROM banks WHERE owner_id = ? ORDER BY updated_at DESC').all(userId)
    : db.prepare('SELECT * FROM banks ORDER BY updated_at DESC').all();
  return rows.map(metaOf);
}

export function readBank(dataDir, id) {
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM banks WHERE id = ?').get(String(id));
  if (!row) return null;
  const qs = db.prepare('SELECT json FROM bank_questions WHERE bank_id = ? ORDER BY idx').all(String(id));
  return Object.assign(metaOf(row), {
    questions: qs.map((q) => parseJson(q.json, null)).filter(Boolean),
  });
}

function attemptDay(a) {
  if (a && /^\d{4}-\d{2}-\d{2}$/.test(String(a.day || ''))) return String(a.day);
  const d = new Date(a && a.at ? a.at : '');
  if (isNaN(d.getTime())) return String((a && a.at) || '').slice(0, 10);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

export function appendAttempts(dataDir, userId, attempts) {
  const list = (attempts || []).filter((a) => a && a.id);
  if (!list.length) return 0;
  const db = openDb(dataDir);
  let added = 0;
  tx(db, () => {
    const st = db.prepare('INSERT OR IGNORE INTO attempts(id, user_id, day, at, json) VALUES(?,?,?,?,?)');
    for (const a of list) {
      const r = st.run(String(a.id), String(userId), attemptDay(a), String(a.at || ''), JSON.stringify({ ...a, userId }));
      added += Number(r.changes) || 0;
    }
  });
  return added;
}

// 统计仍按原始 JSON 聚合，字段增减不需要改表结构。
export function stats(dataDir, userId) {
  const db = openDb(dataDir);
  const rows = db.prepare('SELECT day, json FROM attempts WHERE user_id = ?').all(String(userId));
  const out = { total: 0, correct: 0, today: 0, todayCorrect: 0, days: {} };
  const now = new Date();
  const ymd = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
  for (const r of rows) {
    const a = parseJson(r.json, {});
    out.total++;
    if (a.correct) out.correct++;
    const d = r.day || attemptDay(a);
    if (d) out.days[d] = (out.days[d] || 0) + 1;
    if (d === ymd) { out.today++; if (a.correct) out.todayCorrect++; }
  }
  return out;
}
