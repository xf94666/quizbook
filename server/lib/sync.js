// 同步指针：每个账号只存“最新数据指纹 + 版本号 + 每台设备上次同步到的指纹”，
// 不存记录、资料正文或文件。数据存 SQLite（sync_state / sync_devices）。
import { openDb, tx } from './db.js';

const MAX_DEVICES = 20;
const MAX_RECENT = 10;

function fail(message, status) {
  const e = new Error(message);
  e.status = status || 400;
  return e;
}

function checkUid(uid) {
  const id = String(uid || '');
  if (!/^[A-Za-z0-9_-]{1,40}$/.test(id)) throw fail('账号 ID 不正确');
  return id;
}

function parseJson(s, fallback) {
  try { return JSON.parse(s); } catch (e) { return fallback; }
}

function emptyState(uid) {
  return { schema: 1, uid, seq: 0, latest: null, devices: {}, recent: [] };
}

function readState(dataDir, uid) {
  const id = checkUid(uid);
  const db = openDb(dataDir);
  const row = db.prepare('SELECT * FROM sync_state WHERE user_id = ?').get(id);
  if (!row) return emptyState(id);
  const devices = {};
  const devs = db.prepare('SELECT * FROM sync_devices WHERE user_id = ?').all(id);
  for (const d of devs) {
    devices[d.device_id] = {
      id: d.device_id,
      name: d.name || '',
      baseHash: d.base_hash || '',
      baseSeq: Number(d.base_seq) || 0,
      firstSeen: d.first_seen || '',
      lastSeen: d.last_seen || '',
      summary: parseJson(d.summary, null),
    };
  }
  return {
    schema: 1,
    uid: id,
    seq: Number(row.seq) || 0,
    latest: parseJson(row.latest_json, null),
    devices,
    recent: parseJson(row.recent_json, []),
  };
}

function writeState(dataDir, state) {
  const id = checkUid(state.uid);
  const db = openDb(dataDir);
  const latest = state.latest || null;
  tx(db, () => {
    db.prepare(`INSERT INTO sync_state(user_id, seq, latest_hash, latest_seq, latest_device_id, latest_device_name, latest_at, latest_json, recent_json)
      VALUES(?,?,?,?,?,?,?,?,?)
      ON CONFLICT(user_id) DO UPDATE SET
        seq = excluded.seq,
        latest_hash = excluded.latest_hash,
        latest_seq = excluded.latest_seq,
        latest_device_id = excluded.latest_device_id,
        latest_device_name = excluded.latest_device_name,
        latest_at = excluded.latest_at,
        latest_json = excluded.latest_json,
        recent_json = excluded.recent_json`)
      .run(id,
        Number(state.seq) || 0,
        latest ? latest.hash : null,
        latest ? Number(latest.seq) || 0 : null,
        latest ? latest.deviceId : null,
        latest ? latest.deviceName : null,
        latest ? latest.at : null,
        latest ? JSON.stringify(latest) : null,
        JSON.stringify(state.recent || []));

    const ids = Object.keys(state.devices || {});
    const st = db.prepare(`INSERT INTO sync_devices(user_id, device_id, name, base_hash, base_seq, first_seen, last_seen, summary)
      VALUES(?,?,?,?,?,?,?,?)
      ON CONFLICT(user_id, device_id) DO UPDATE SET
        name = excluded.name,
        base_hash = excluded.base_hash,
        base_seq = excluded.base_seq,
        first_seen = excluded.first_seen,
        last_seen = excluded.last_seen,
        summary = excluded.summary`);
    for (const key of ids) {
      const d = state.devices[key];
      if (!d || !d.id) continue;
      st.run(id, d.id, d.name || '', d.baseHash || '', Number(d.baseSeq) || 0,
        d.firstSeen || '', d.lastSeen || '', d.summary ? JSON.stringify(d.summary) : null);
    }
    if (ids.length) {
      const marks = ids.map(() => '?').join(',');
      db.prepare(`DELETE FROM sync_devices WHERE user_id = ? AND device_id NOT IN (${marks})`)
        .run(id, ...ids);
    } else {
      db.prepare('DELETE FROM sync_devices WHERE user_id = ?').run(id);
    }
  });
}

function cleanHash(v) {
  const h = String(v || '').trim().toLowerCase();
  if (!/^[a-f0-9]{64}$/.test(h)) throw fail('数据指纹需要 64 位十六进制');
  return h;
}

function cleanDeviceId(v) {
  const id = String(v || '').trim();
  if (!/^[A-Za-z0-9_-]{4,40}$/.test(id)) throw fail('设备 ID 不正确');
  return id;
}

function cleanName(v) {
  return String(v || '').replace(/[\r\n\t]/g, ' ').trim().slice(0, 40) || '未命名设备';
}

function cleanSummary(v) {
  const n = (x) => Math.max(0, Math.min(9999999, Math.floor(Number(x) || 0)));
  return {
    records: n(v && v.records),
    files: n(v && v.files),
    categories: n(v && v.categories),
  };
}

function publicLatest(latest) {
  if (!latest) return null;
  return {
    hash: latest.hash,
    seq: latest.seq,
    deviceId: latest.deviceId,
    deviceName: latest.deviceName,
    at: latest.at,
    summary: latest.summary || { records: 0, files: 0, categories: 0 },
  };
}

function publicDevices(state) {
  return Object.keys(state.devices)
    .map((k) => state.devices[k])
    .filter((d) => d && d.id)
    .sort((a, b) => String(b.lastSeen || '').localeCompare(String(a.lastSeen || '')))
    .map((d) => ({
      id: d.id,
      name: d.name,
      baseSeq: Number(d.baseSeq) || 0,
      firstSeen: d.firstSeen || '',
      lastSeen: d.lastSeen || '',
    }));
}

function ensureDevice(state, body, now) {
  const id = cleanDeviceId(body.deviceId);
  const name = cleanName(body.deviceName);
  let d = state.devices[id];
  if (!d) {
    d = { id, name, baseHash: '', baseSeq: 0, firstSeen: now, lastSeen: now };
    state.devices[id] = d;
  }
  d.name = name;
  d.lastSeen = now;
  return d;
}

function trimDevices(state, keepId) {
  const list = Object.values(state.devices);
  if (list.length <= MAX_DEVICES) return;
  const drop = list
    .filter((d) => d.id !== keepId)
    .sort((a, b) => String(a.lastSeen || '').localeCompare(String(b.lastSeen || '')))
    .slice(0, list.length - MAX_DEVICES);
  drop.forEach((d) => { delete state.devices[d.id]; });
}

function view(state, device, extra) {
  return Object.assign({
    ok: true,
    seq: state.seq,
    latest: publicLatest(state.latest),
    devices: publicDevices(state),
    device: device ? {
      id: device.id,
      name: device.name,
      baseSeq: Number(device.baseSeq) || 0,
      firstSync: !device.baseHash,
    } : null,
  }, extra || {});
}

export function getSyncState(dataDir, user) {
  const state = readState(dataDir, user.id);
  return view(state, null);
}

export function checkSync(dataDir, user, body = {}) {
  const hash = cleanHash(body.hash);
  const summary = cleanSummary(body.summary);
  const state = readState(dataDir, user.id);
  const now = new Date().toISOString();
  const device = ensureDevice(state, body, now);
  let status;

  if (!state.latest) {
    status = 'empty';
  } else if (hash === state.latest.hash) {
    status = 'synced';
    device.baseHash = hash;
    device.baseSeq = state.seq;
  } else if (device.baseHash && device.baseHash === state.latest.hash) {
    status = 'ahead';
  } else if (device.baseHash && device.baseHash === hash) {
    status = 'behind';
  } else {
    status = 'diverged';
  }

  if (summary && status !== 'behind') {
    // 只在设备主动上报时保留它自报的规模，供另一台设备判断“大概有多少内容”
    device.summary = summary;
  }
  // 改名后即使没有新数据，也把“最新设备”的显示名同步过来
  if (state.latest && state.latest.deviceId === device.id) state.latest.deviceName = device.name;
  writeState(dataDir, state);
  return view(state, device, { status });
}

export function commitSync(dataDir, user, body = {}) {
  const hash = cleanHash(body.hash);
  const summary = cleanSummary(body.summary);
  const baseSeq = Math.max(0, Math.floor(Number(body.baseSeq) || 0));
  const force = body.force === true;
  const state = readState(dataDir, user.id);
  const now = new Date().toISOString();
  const device = ensureDevice(state, body, now);

  if (state.latest && state.latest.hash === hash) {
    device.baseHash = hash;
    device.baseSeq = state.seq;
    writeState(dataDir, state);
    return view(state, device, { status: 'synced' });
  }

  if (state.seq !== baseSeq && !force) {
    return view(state, device, {
      ok: false,
      status: 'stale',
      error: '服务器指针已经变了，请先检查再提交',
    });
  }

  const seq = state.seq + 1;
  state.seq = seq;
  state.latest = {
    hash,
    seq,
    deviceId: device.id,
    deviceName: device.name,
    at: now,
    summary,
  };
  device.baseHash = hash;
  device.baseSeq = seq;
  device.summary = summary;
  state.recent.push({ hash, seq, deviceId: device.id, deviceName: device.name, at: now });
  if (state.recent.length > MAX_RECENT) state.recent = state.recent.slice(-MAX_RECENT);
  trimDevices(state, device.id);
  writeState(dataDir, state);
  return view(state, device, { status: 'synced' });
}
