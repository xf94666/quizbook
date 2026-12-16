// 把旧版散落的 JSON / JSONL 一次性搬进 SQLite。
// 旧文件不删除，迁移用 INSERT OR IGNORE，可重复执行；成功后写 legacy_migrated 标记。
import fs from 'node:fs';
import path from 'node:path';
import { openDb, getMeta, setMeta, ensureGroup, tx } from './db.js';

function readJson(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch (e) { return fallback; }
}

function lines(file) {
  try {
    return fs.readFileSync(file, 'utf8').split('\n').filter((l) => l.trim());
  } catch (e) {
    return [];
  }
}

function hasLegacy(dataDir) {
  return fs.existsSync(path.join(dataDir, 'accounts.json'))
    || fs.existsSync(path.join(dataDir, 'banks'))
    || fs.existsSync(path.join(dataDir, 'sync'));
}

function importAccounts(db, dataDir, out) {
  const acc = readJson(path.join(dataDir, 'accounts.json'), null);
  if (!acc || !Array.isArray(acc.users)) return;
  for (const g of (Array.isArray(acc.groups) ? acc.groups : [])) {
    if (!g || !g.id) continue;
    ensureGroup(db, String(g.id), String(g.name || g.id));
    out.groups++;
  }
  ensureGroup(db, 'g1', '我的圈子');
  const st = db.prepare(`INSERT OR IGNORE INTO users
    (id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash, created_at)
    VALUES(?,?,?,?,?,?,?,?,?)`);
  for (const u of acc.users) {
    if (!u || !u.id || !u.name) continue;
    const r = st.run(
      String(u.id),
      String(u.groupId || 'g1'),
      String(u.name),
      String(u.name).toLowerCase(),
      u.passSalt ? String(u.passSalt) : null,
      u.passHash ? String(u.passHash) : null,
      u.pinSalt ? String(u.pinSalt) : null,
      u.pinHash ? String(u.pinHash) : null,
      u.createdAt ? String(u.createdAt) : null,
    );
    out.users += Number(r.changes) || 0;
  }
}

function importBanks(db, dataDir, out) {
  const dir = path.join(dataDir, 'banks');
  let names = [];
  try { names = fs.readdirSync(dir); } catch (e) { return; }
  const bankSt = db.prepare(`INSERT OR IGNORE INTO banks
    (id, owner_id, owner_group, title, subject, version, updated_at, topics, report)
    VALUES(?,?,?,?,?,?,?,?,?)`);
  const qSt = db.prepare('INSERT OR IGNORE INTO bank_questions(bank_id, idx, json) VALUES(?,?,?)');
  for (const name of names) {
    const meta = readJson(path.join(dir, name, 'meta.json'), null);
    if (!meta || !meta.id) continue;
    const r = bankSt.run(
      String(meta.id),
      String(meta.ownerId || 'u1'),
      String(meta.ownerGroup || 'g1'),
      String(meta.title || '未命名题库'),
      String(meta.subject || ''),
      Number(meta.version) || 1,
      String(meta.updatedAt || ''),
      JSON.stringify(meta.topics || []),
      meta.report ? JSON.stringify(meta.report) : null,
    );
    if (Number(r.changes)) out.banks++;
    const qs = lines(path.join(dir, name, 'questions.jsonl'));
    for (let i = 0; i < qs.length; i++) {
      const q = qs[i];
      try { JSON.parse(q); } catch (e) { continue; }
      qSt.run(String(meta.id), i, q);
      out.questions++;
    }
  }
}

function importAttempts(db, dataDir, out) {
  const root = path.join(dataDir, 'users');
  let uids = [];
  try { uids = fs.readdirSync(root); } catch (e) { return; }
  const st = db.prepare('INSERT OR IGNORE INTO attempts(id, user_id, day, at, json) VALUES(?,?,?,?,?)');
  for (const uid of uids) {
    const dir = path.join(root, uid, 'attempts');
    let files = [];
    try { files = fs.readdirSync(dir); } catch (e) { continue; }
    for (const f of files) {
      if (!f.endsWith('.jsonl')) continue;
      for (const line of lines(path.join(dir, f))) {
        let a;
        try { a = JSON.parse(line); } catch (e) { continue; }
        if (!a || !a.id) continue;
        const day = /^\d{4}-\d{2}-\d{2}$/.test(String(a.day || ''))
          ? String(a.day) : String(a.at || '').slice(0, 10);
        const r = st.run(String(a.id), String(uid), day, String(a.at || ''), JSON.stringify({ ...a, userId: uid }));
        out.attempts += Number(r.changes) || 0;
      }
    }
  }
}

function importSync(db, dataDir, out) {
  const dir = path.join(dataDir, 'sync');
  let files = [];
  try { files = fs.readdirSync(dir); } catch (e) { return; }
  const stateSt = db.prepare(`INSERT OR IGNORE INTO sync_state
    (user_id, seq, latest_hash, latest_seq, latest_device_id, latest_device_name, latest_at, latest_json, recent_json)
    VALUES(?,?,?,?,?,?,?,?,?)`);
  const devSt = db.prepare(`INSERT OR IGNORE INTO sync_devices
    (user_id, device_id, name, base_hash, base_seq, first_seen, last_seen, summary)
    VALUES(?,?,?,?,?,?,?,?)`);
  for (const f of files) {
    if (!f.endsWith('.json')) continue;
    const s = readJson(path.join(dir, f), null);
    if (!s || !s.uid) continue;
    const latest = s.latest || null;
    const r = stateSt.run(
      String(s.uid),
      Number(s.seq) || 0,
      latest ? latest.hash : null,
      latest ? Number(latest.seq) || 0 : null,
      latest ? latest.deviceId : null,
      latest ? latest.deviceName : null,
      latest ? latest.at : null,
      latest ? JSON.stringify(latest) : null,
      JSON.stringify(Array.isArray(s.recent) ? s.recent : []),
    );
    if (Number(r.changes)) out.sync++;
    for (const key of Object.keys(s.devices || {})) {
      const d = s.devices[key];
      if (!d || !d.id) continue;
      devSt.run(String(s.uid), String(d.id), String(d.name || ''), String(d.baseHash || ''),
        Number(d.baseSeq) || 0, String(d.firstSeen || ''), String(d.lastSeen || ''),
        d.summary ? JSON.stringify(d.summary) : null);
    }
  }
}

export function migrateLegacy(dataDir) {
  const db = openDb(dataDir);
  if (getMeta(db, 'legacy_migrated') === '1') {
    return { skipped: true, reason: '已经迁移过' };
  }
  if (!hasLegacy(dataDir)) {
    setMeta(db, 'legacy_migrated', '1');
    return { skipped: true, reason: '没有旧数据' };
  }
  const out = { skipped: false, groups: 0, users: 0, banks: 0, questions: 0, attempts: 0, sync: 0 };
  tx(db, () => {
    importAccounts(db, dataDir, out);
    importBanks(db, dataDir, out);
    importAttempts(db, dataDir, out);
    importSync(db, dataDir, out);
    setMeta(db, 'legacy_migrated', '1');
  });
  return out;
}

export function migrateIfNeeded(dataDir) {
  return migrateLegacy(dataDir);
}
