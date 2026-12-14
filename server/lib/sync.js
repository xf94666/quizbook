// 同步指针：每个账号只存“最新数据指纹 + 版本号 + 每台设备上次同步到的指纹”，
// 不存记录、资料正文或文件。哈希由客户端算，服务端只负责比较和记录时间/设备。
import fs from 'node:fs';
import path from 'node:path';

const MAX_DEVICES = 20;
const MAX_RECENT = 10;

function fail(message, status) {
  const e = new Error(message);
  e.status = status || 400;
  return e;
}

function syncDir(dataDir) { return path.join(dataDir, 'sync'); }

function statePath(dataDir, uid) {
  const id = String(uid || '');
  if (!/^[A-Za-z0-9_-]{1,40}$/.test(id)) throw fail('账号 ID 不正确');
  return path.join(syncDir(dataDir), id + '.json');
}

function emptyState(uid) {
  return { schema: 1, uid, seq: 0, latest: null, devices: {}, recent: [] };
}

function readState(dataDir, uid) {
  let raw;
  try { raw = fs.readFileSync(statePath(dataDir, uid), 'utf8'); }
  catch (e) { if (e.code === 'ENOENT') return emptyState(uid); throw fail('同步状态读取失败', 500); }
  let s;
  try { s = JSON.parse(raw); } catch (e) { throw fail('同步状态已损坏，请检查 data/sync/ 下的文件', 500); }
  if (!s || typeof s !== 'object') throw fail('同步状态格式不正确', 500);
  if (!s.devices || typeof s.devices !== 'object') s.devices = {};
  if (!Array.isArray(s.recent)) s.recent = [];
  s.seq = Number(s.seq) || 0;
  return s;
}

function writeState(dataDir, state) {
  fs.mkdirSync(syncDir(dataDir), { recursive: true });
  const target = statePath(dataDir, state.uid);
  const tmp = target + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(state, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, target);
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
