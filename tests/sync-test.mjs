// 服务端账号 + 同步指针 + 私有资料的端到端测试。
// 跑法：node tests/sync-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '..');
const PORT = 8741;
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-sync-'));
const BASE = 'http://127.0.0.1:' + PORT;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

let server;
function startServer() {
  server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT) },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let log = '';
  server.stdout.on('data', (d) => { log += d.toString(); });
  server.stderr.on('data', (d) => { log += d.toString(); });
  return { log: () => log };
}
async function stopServer() {
  if (!server) return;
  server.kill();
  await new Promise((r) => server.once('exit', r));
  server = null;
}
async function waitServer() {
  for (let i = 0; i < 80; i++) {
    try {
      const r = await fetch(BASE + '/api/v1/auth/status');
      if (r.ok) return;
    } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready');
}
async function api(p, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  if (opt.body != null) headers['Content-Type'] = 'application/json';
  const r = await fetch(BASE + p, {
    method: opt.method || 'GET',
    headers,
    body: opt.body == null ? undefined : JSON.stringify(opt.body),
  });
  let j = null;
  try { j = await r.json(); } catch (e) {}
  return { status: r.status, json: j };
}

let boot = startServer();
try {
  await waitServer();

  const st0 = await api('/api/v1/auth/status');
  check('空服务器需要创建第一个账号', st0.json && st0.json.needsSetup === true, JSON.stringify(st0.json));

  const reg = await api('/api/v1/auth/register', { method: 'POST', body: { name: '甲', pin: '123456' } });
  const tokenA = reg.json && reg.json.token;
  check('第一个账号可直接创建', reg.status === 200 && !!tokenA && reg.json.user.id === 'u1', JSON.stringify(reg.json && reg.json.user));

  const me = await api('/api/v1/auth/me', { token: tokenA });
  check('token 可换回账号', me.status === 200 && me.json.user.name === '甲', JSON.stringify(me.json));

  const H1 = 'a'.repeat(64);
  const H2 = 'b'.repeat(64);
  const H3 = 'c'.repeat(64);
  const sum = (n) => ({ records: n, files: 0, categories: 0 });

  let r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_alpha', deviceName: 'Windows 电脑', hash: H1, summary: sum(0) } });
  check('第一次检查返回 empty', r.status === 200 && r.json.status === 'empty' && r.json.seq === 0, JSON.stringify(r.json));

  r = await api('/api/v1/sync/commit', { method: 'POST', token: tokenA, body: { deviceId: 'dev_alpha', deviceName: 'Windows 电脑', hash: H1, baseSeq: 0, summary: sum(2) } });
  check('第一台设备可提交指针', r.status === 200 && r.json.seq === 1 && r.json.latest.deviceName === 'Windows 电脑', JSON.stringify(r.json));

  r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_alpha', deviceName: 'Windows 电脑', hash: H1, summary: sum(2) } });
  check('同一指纹返回 synced', r.json.status === 'synced' && r.json.device.firstSync === false, JSON.stringify(r.json));

  r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_beta', deviceName: '安卓平板', hash: H2, summary: sum(0) } });
  check('新设备不同指纹返回 diverged 且标记 firstSync', r.json.status === 'diverged' && r.json.device.firstSync === true, JSON.stringify(r.json));

  r = await api('/api/v1/sync/commit', { method: 'POST', token: tokenA, body: { deviceId: 'dev_beta', deviceName: '安卓平板', hash: H2, baseSeq: 0, summary: sum(0) } });
  check('旧 baseSeq 提交被 409 拦下', r.status === 409 && r.json.status === 'stale', JSON.stringify(r.json));

  r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_beta', deviceName: '安卓平板', hash: H1, summary: sum(2) } });
  check('第二台设备看到相同指纹后变成 synced', r.json.status === 'synced', JSON.stringify(r.json));

  r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_beta', deviceName: '安卓平板', hash: H2, summary: sum(3) } });
  check('只有本机变化时返回 ahead', r.json.status === 'ahead', JSON.stringify(r.json));

  r = await api('/api/v1/sync/commit', { method: 'POST', token: tokenA, body: { deviceId: 'dev_beta', deviceName: '安卓平板', hash: H2, baseSeq: 1, summary: sum(3) } });
  check('本机较新可提交，最新设备换成平板', r.status === 200 && r.json.seq === 2 && r.json.latest.deviceName === '安卓平板', JSON.stringify(r.json));

  r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_alpha', deviceName: 'Windows 电脑', hash: H1, summary: sum(2) } });
  check('另一台设备返回 behind 并带上最新设备与时间', r.json.status === 'behind' && r.json.latest.deviceName === '安卓平板' && !!r.json.latest.at, JSON.stringify(r.json));

  r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_alpha', deviceName: 'Windows 电脑', hash: H3, summary: sum(4) } });
  check('两边都改过返回 diverged', r.json.status === 'diverged', JSON.stringify(r.json));

  r = await api('/api/v1/sync/commit', { method: 'POST', token: tokenA, body: { deviceId: 'dev_alpha', deviceName: 'Windows 电脑', hash: H3, baseSeq: 0, force: true, summary: sum(4) } });
  check('force 可让用户手动以本机为准', r.status === 200 && r.json.seq === 3 && r.json.latest.deviceId === 'dev_alpha', JSON.stringify(r.json));

  const state = await api('/api/v1/sync/state', { token: tokenA });
  check('状态接口返回两台设备', state.status === 200 && state.json.devices.length === 2, JSON.stringify(state.json.devices));

  const invite = fs.readFileSync(path.join(DATA, 'invite.txt'), 'utf8').trim();
  r = await api('/api/v1/auth/register', { method: 'POST', body: { name: '乙', pin: '654321', invite } });
  const tokenB = r.json && r.json.token;
  check('第二个账号需要邀请码并可创建', r.status === 200 && !!tokenB && r.json.user.id === 'u2', JSON.stringify(r.json));

  const txt = Buffer.from('这是甲的私人资料').toString('base64');
  r = await api('/api/v1/files', { method: 'POST', token: tokenA, body: { name: '私人笔记.txt', data: txt, category: '私人分类' } });
  check('甲上传资料默认 private', r.status === 200 && r.json.file.visibility === 'private', JSON.stringify(r.json.file));

  const filesA = await api('/api/v1/files', { token: tokenA });
  const filesB = await api('/api/v1/files', { token: tokenB });
  check('甲能看到自己的资料', filesA.json.files.length === 1, JSON.stringify(filesA.json.files));
  check('乙看不到甲的资料', filesB.json.files.length === 0, JSON.stringify(filesB.json.files));

  const catB = await api('/api/v1/categories', { token: tokenB });
  check('乙也看不到甲的分类名', !catB.json.categories.includes('私人分类'), JSON.stringify(catB.json.categories));

  const noAuth = await api('/api/v1/sync/check', { method: 'POST', body: { deviceId: 'dev_x', deviceName: 'x', hash: H1 } });
  check('未登录不能提交同步检查', noAuth.status === 401, String(noAuth.status));

  await stopServer();
  startServer();
  await waitServer();
  const after = await api('/api/v1/sync/state', { token: tokenA });
  check('服务重启后指针还在', after.json.seq === 3 && after.json.latest.deviceId === 'dev_alpha', JSON.stringify(after.json));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  await stopServer();
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}
