// HTTP 侧的加固回归：回环监听、安全头、URL token 限制、按账号锁定。
// 跑法：node tests/security-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8742;
const BASE = 'http://127.0.0.1:' + PORT;
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-security-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_HOST: '127.0.0.1' },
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
  let j = null;
  try { j = await r.json(); } catch (e) {}
  return { status: r.status, json: j, headers: r.headers, text: j ? '' : await r.text().catch(() => '') };
}

let token = '';
try {
  await waitServer();
  check('配置后只监听回环地址', /只监听 127\.0\.0\.1/.test(log), log.split('\n').slice(0, 4).join(' | '));

  const st = await fetch(BASE + '/api/v1/auth/status');
  check('API 不再放通配 CORS', !st.headers.get('access-control-allow-origin'), String(st.headers.get('access-control-allow-origin')));
  check('API 有 nosniff / frame / referrer / HSTS', 
    st.headers.get('x-content-type-options') === 'nosniff' &&
    st.headers.get('x-frame-options') === 'DENY' &&
    st.headers.get('referrer-policy') === 'no-referrer' &&
    !!st.headers.get('strict-transport-security'),
    JSON.stringify({ n: st.headers.get('x-content-type-options'), f: st.headers.get('x-frame-options'), r: st.headers.get('referrer-policy'), h: st.headers.get('strict-transport-security') }));

  const root = await fetch(BASE + '/');
  check('静态页也不允许被嵌入且不放通 CORS', 
    root.headers.get('x-frame-options') === 'DENY' && !root.headers.get('access-control-allow-origin'),
    JSON.stringify({ f: root.headers.get('x-frame-options'), c: root.headers.get('access-control-allow-origin') }));

  const reg = await api('/api/v1/auth/register', { method: 'POST', body: { name: '安全测试', pin: '123456' } });
  token = reg.json && reg.json.token || '';
  check('注册拿到 token', reg.status === 200 && !!token, String(reg.status));

  let r = await api('/api/v1/sync/state?token=' + encodeURIComponent(token));
  check('JSON 接口不再接受 URL token', r.status === 401, String(r.status));

  r = await api('/api/v1/sync/state', { token });
  check('Authorization 头仍能访问 JSON 接口', r.status === 200, String(r.status));

  const txt = Buffer.from('私有资料').toString('base64');
  r = await api('/api/v1/files', { method: 'POST', token, body: { name: '私有.txt', data: txt, category: '测试' } });
  const fileId = r.json && r.json.file && r.json.file.id;
  check('上传资料成功', r.status === 200 && !!fileId, JSON.stringify(r.json && r.json.file));

  const rawWithQuery = await fetch(BASE + '/api/v1/files/' + fileId + '/raw?token=' + encodeURIComponent(token));
  const rawBody = await rawWithQuery.text();
  check('文件流仍可用 URL token 加载', rawWithQuery.status === 200 && rawBody === '私有资料', String(rawWithQuery.status));

  const rawNoToken = await fetch(BASE + '/api/v1/files/' + fileId + '/raw');
  check('文件流没有 token 时拒绝', rawNoToken.status === 401, String(rawNoToken.status));

  // 同一账号连续错 10 次后，即使 PIN 正确也锁定 10 分钟
  for (let i = 0; i < 10; i++) {
    await api('/api/v1/auth/login', { method: 'POST', body: { name: '安全测试', pin: '000000' } });
  }
  const locked = await api('/api/v1/auth/login', { method: 'POST', body: { name: '安全测试', pin: '123456' } });
  check('账号连续失败后会被锁定', locked.status === 429, String(locked.status));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}
