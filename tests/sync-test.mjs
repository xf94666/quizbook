// 服务端账号 + 同步指针 + 私有资料的端到端测试。
// 跑法：node tests/sync-test.mjs
import { spawn, spawnSync } from 'node:child_process';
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
    env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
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
  check('空服务器状态：没有账号、要邀请码', st0.json && st0.json.needsSetup === true && st0.json.inviteRequired === true, JSON.stringify(st0.json));

  let r = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'jia', password: 'jia12345' } });
  check('不填邀请码注册被拒（第一个账号也一样）', r.status === 403, JSON.stringify(r.json));

  const reg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'jia', password: 'jia12345', invite: 'test123' } });
  const tokenA = reg.json && reg.json.token;
  check('带邀请码可注册，角色是 member', reg.status === 200 && !!tokenA && reg.json.user.id === 'u1' && reg.json.user.role === 'member', JSON.stringify(reg.json && reg.json.user));

  const me = await api('/api/v1/auth/me', { token: tokenA });
  check('token 可换回账号且带角色', me.status === 200 && me.json.user.name === 'jia' && me.json.user.role === 'member', JSON.stringify(me.json));

  const H1 = 'a'.repeat(64);
  const H2 = 'b'.repeat(64);
  const H3 = 'c'.repeat(64);
  const sum = (n) => ({ records: n, files: 0, categories: 0 });

  r = await api('/api/v1/sync/check', { method: 'POST', token: tokenA, body: { deviceId: 'dev_alpha', deviceName: 'Windows 电脑', hash: H1, summary: sum(0) } });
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

  r = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'yier', password: 'yier1234', invite: 'TEST123' } });
  const tokenB = r.json && r.json.token;
  check('第二个账号需要邀请码并可创建', r.status === 200 && !!tokenB && r.json.user.id === 'u2' && r.json.user.role === 'member', JSON.stringify(r.json));

  r = await api('/api/v1/attempts', { method: 'POST', token: tokenA, body: { attempts: [{ id: 'a1', bankId: 'b1', qid: 'q1', at: new Date().toISOString(), day: '2026-12-16', correct: true, ms: 1200, mode: 'seq' }] } });
  check('练习记录可上传', r.status === 200 && r.json.accepted === 1, JSON.stringify(r.json));

  const roleTool = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'role', 'jia', 'admin'], { encoding: 'utf8' });
  check('管理员工具可标角色', roleTool.status === 0, (roleTool.stdout || '') + (roleTool.stderr || ''));
  const meAdmin = await api('/api/v1/auth/me', { token: tokenA });
  check('角色改动不用重新登录就生效', meAdmin.status === 200 && meAdmin.json.user.role === 'admin', JSON.stringify(meAdmin.json));

  const offTool = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'invite-required', 'off'], { encoding: 'utf8' });
  check('管理员工具可关掉邀请码', offTool.status === 0, (offTool.stdout || '') + (offTool.stderr || ''));
  const stOff = await api('/api/v1/auth/status');
  check('状态接口反映邀请码已关闭', stOff.json && stOff.json.inviteRequired === false, JSON.stringify(stOff.json));
  r = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'bing', password: 'bing12345' } });
  check('关掉后不用邀请码也能注册', r.status === 200 && r.json.user.id === 'u3', JSON.stringify(r.json));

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
