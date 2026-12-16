// 初始密码管理员 + 强制改密 + 普通用户改自己账号/密码的接口回归。
// 跑法：node tests/account-password-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8749;
const BASE = 'http://127.0.0.1:' + PORT;
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-pass-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

function cli(args) {
  return spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs')].concat(args, ['--data', DATA]), { encoding: 'utf8' });
}

const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_HOST: '127.0.0.1', QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let log = '';
server.stdout.on('data', (d) => { log += d.toString(); });
server.stderr.on('data', (d) => { log += d.toString(); });

async function waitServer() {
  for (let i = 0; i < 80; i++) {
    try { if ((await fetch(BASE + '/api/v1/auth/status')).ok) return; } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready: ' + log);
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
  const text = await r.text();
  let j = null;
  try { j = JSON.parse(text); } catch (e) {}
  return { status: r.status, json: j, text: text };
}

try {
  await waitServer();

  // 先建管理员：初始密码 12345678，必须首次登录改密
  const made = cli(['create-admin', 'admin', '12345678']);
  check('CLI 能创建初始密码管理员', made.status === 0 && /已创建管理员/.test(made.stdout || ''), (made.stdout || made.stderr).slice(0, 160));
  const statusOut = cli(['status']);
  check('status 标出管理员和需改密', statusOut.status === 0 && /\[admin\] \[需改密\]/.test(statusOut.stdout || ''), (statusOut.stdout || '').slice(0, 200));
  const dup = cli(['create-admin', 'admin', '12345678']);
  check('重复创建同名管理员被拒', dup.status === 1, (dup.stderr || '').slice(0, 120));

  let r = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'admin', password: '12345678' } });
  check('管理员能用初始密码登录', r.status === 200 && !!r.json.token, r.status + ' ' + r.text.slice(0, 120));
  const adminToken = r.json && r.json.token;
  check('登录响应带 mustChangePassword=true', r.json && r.json.user && r.json.user.mustChangePassword === true, JSON.stringify(r.json && r.json.user));
  check('登录响应带 role=admin', r.json && r.json.user && r.json.user.role === 'admin', JSON.stringify(r.json && r.json.user));

  r = await api('/api/v1/auth/me', { token: adminToken });
  check('/auth/me 也带 mustChangePassword', r.status === 200 && r.json.user.mustChangePassword === true, JSON.stringify(r.json && r.json.user));

  r = await api('/api/v1/sync/state', { token: adminToken });
  check('改密前访问业务接口被 403 挡住', r.status === 403 && r.json && r.json.code === 'must_change_password', r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/state', { token: adminToken });
  check('改密前管理接口也进不去', r.status === 403 && r.json.code === 'must_change_password', r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/auth/change-password', { token: adminToken, method: 'POST', body: { oldPassword: 'wrong', newPassword: 'Admin12345' } });
  check('当前密码不对被拒', r.status === 400 && /当前密码/.test(r.json.error || ''), r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/change-password', { token: adminToken, method: 'POST', body: { oldPassword: '12345678', newPassword: 'short' } });
  check('新密码太短/太弱被拒', r.status === 400, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/change-password', { token: adminToken, method: 'POST', body: { oldPassword: '12345678', newPassword: '12345678' } });
  check('新旧密码一样被拒', r.status === 400, r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/auth/change-password', { token: adminToken, method: 'POST', body: { oldPassword: '12345678', newPassword: 'Admin12345' } });
  check('管理员改密成功', r.status === 200 && r.json.user && r.json.user.mustChangePassword === false, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/state', { token: adminToken });
  check('改密后管理接口正常', r.status === 200 && r.json.ok === true, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/sync/state', { token: adminToken });
  check('改密后同步接口正常', r.status === 200, r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'admin', password: '12345678' } });
  check('改密后旧密码不能登录', r.status === 401, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'admin', password: 'Admin12345' } });
  check('改密后新密码能登录', r.status === 200 && r.json.user.mustChangePassword === false, r.status + ' ' + r.text.slice(0, 120));

  // 普通用户：注册后也能改自己的账号和密码
  r = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'member1', password: 'Member123', invite: 'TEST123' } });
  check('普通用户注册成功', r.status === 200 && r.json.user.role === 'member', r.status + ' ' + r.text.slice(0, 120));
  const memberToken = r.json.token;
  check('注册账号不需要强制改密', r.json.user.mustChangePassword === false, JSON.stringify(r.json.user));

  r = await api('/api/v1/auth/change-name', { token: memberToken, method: 'POST', body: { name: 'member2', password: 'bad' } });
  check('改名密码不对被拒', r.status === 400 && /当前密码/.test(r.json.error || ''), r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/change-name', { token: memberToken, method: 'POST', body: { name: 'admin', password: 'Member123' } });
  check('改成别人的账号被拒', r.status === 409, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/change-name', { token: memberToken, method: 'POST', body: { name: 'member2', password: 'Member123' } });
  check('普通用户改自己的账号成功', r.status === 200 && r.json.user.name === 'member2', r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'member2', password: 'Member123' } });
  check('改名后新账号能登录', r.status === 200, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'member1', password: 'Member123' } });
  check('旧账号名不能登录', r.status === 401, r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/auth/change-password', { token: memberToken, method: 'POST', body: { oldPassword: 'Member123', newPassword: 'Member456' } });
  check('普通用户改自己的密码成功', r.status === 200 && r.json.user.mustChangePassword === false, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'member2', password: 'Member456' } });
  check('普通用户新密码能登录', r.status === 200, r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/auth/change-password', { method: 'POST', body: { oldPassword: 'Member456', newPassword: 'Member789' } });
  check('未登录不能改密', r.status === 401, String(r.status));
  r = await api('/api/v1/auth/change-name', { method: 'POST', body: { name: 'x123', password: 'Member456' } });
  check('未登录不能改名', r.status === 401, String(r.status));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}