// 问题反馈界面端到端：成员在「我的」提交并自动附带日志，管理员整页查看并标记已处理。
// 跑法：node tests/feedback-ui-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8757;
const APP = 'http://127.0.0.1:' + PORT + '/';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-fb-ui-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}
const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let serverLog = '';
server.stdout.on('data', (d) => { serverLog += d.toString(); });
server.stderr.on('data', (d) => { serverLog += d.toString(); });
async function waitServer() {
  for (let i = 0; i < 80; i++) {
    try { if ((await fetch(APP + 'api/v1/auth/status')).ok) return; } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready: ' + serverLog);
}
async function api(p, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  if (opt.body != null) headers['Content-Type'] = 'application/json';
  const r = await fetch(APP.replace(/\/$/, '') + p, { method: opt.method || 'GET', headers, body: opt.body == null ? undefined : JSON.stringify(opt.body) });
  const text = await r.text();
  let j = null;
  try { j = JSON.parse(text); } catch (e) {}
  return { status: r.status, json: j, text };
}
const chromes = [];
const profiles = [];
async function openPage(tag, cdpPort, width, height) {
  const profile = path.join(outDir, 'chrome-fb-' + tag + '-' + Date.now());
  profiles.push(profile);
  const proc = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=' + cdpPort, '--remote-allow-origins=*',
    '--user-data-dir=' + profile, '--window-size=' + width + ',' + height, APP,
  ], { stdio: 'ignore' });
  chromes.push(proc);
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + cdpPort + '/json/list')).json();
      page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) break;
    } catch (e) {}
    await sleep(200);
  }
  if (!page) throw new Error('Chrome CDP page not found: ' + tag);
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  let seq = 0;
  const pending = new Map();
  const errors = [];
  ws.onmessage = (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.method === 'Runtime.exceptionThrown') {
      const d = msg.params.exceptionDetails;
      errors.push((d.exception && (d.exception.description || d.exception.value)) || d.text || 'exception');
      return;
    }
    if (!msg.id) return;
    const p = pending.get(msg.id);
    if (!p) return;
    pending.delete(msg.id);
    if (msg.error) p.reject(new Error(msg.error.message)); else p.resolve(msg.result);
  };
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
  const evalJs = async (expression) => {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true, userGesture: true });
    if (r.exceptionDetails) {
      const d = r.exceptionDetails;
      throw new Error((d.exception && (d.exception.description || d.exception.value)) || d.text || 'evaluate failed');
    }
    return r.result && r.result.value;
  };
  await send('Page.enable');
  await send('Runtime.enable');
  for (let i = 0; i < 50; i++) {
    if (await evalJs('!!document.querySelector("#view .top")').catch(() => false)) break;
    await sleep(200);
  }
  await sleep(300);
  return {
    tag, evalJs, errors,
    body: () => evalJs('document.body.innerText'),
    click: (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`),
    shot: async (name) => { const r = await send('Page.captureScreenshot', { format: 'png' }); fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64')); },
    login: async (token, user) => {
      await evalJs(`localStorage.setItem('qb.auth', ${JSON.stringify(JSON.stringify({ token, user }))})`);
      await send('Page.reload');
      await sleep(1800);
    },
  };
}
async function waitFor(p, expr, timeout = 8000) {
  const start = Date.now();
  while (Date.now() - start < timeout) {
    try { if (await p.evalJs(expr)) return true; } catch (e) {}
    await sleep(200);
  }
  return false;
}
let A = null;
let B = null;
try {
  await waitServer();
  const bossReg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'boss', password: 'boss12345', invite: 'TEST123' } });
  const memReg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'mem', password: 'mem12345', invite: 'TEST123' } });
  const boss = bossReg.json || {};
  const mem = memReg.json || {};
  spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'role', 'boss', 'admin'], { encoding: 'utf8' });
  if (boss.user) boss.user.role = 'admin';

  A = await openPage('admin', 9253, 1280, 900);
  B = await openPage('member', 9254, 390, 844);
  await A.login(boss.token, boss.user);
  await B.login(mem.token, mem.user);

  await B.click('[data-tab="me"]');
  await sleep(500);
  check('成员「我的」有问题反馈入口', !!await B.evalJs(`!!document.querySelector('[data-act="open-feedback"]')`));
  await B.click('[data-act="open-feedback"]');
  check('点开反馈弹窗', await waitFor(B, `!!document.querySelector('#fbMessage') && !document.getElementById('modal').classList.contains('hidden')`));
  await B.evalJs(`(() => { document.querySelector('#fbMessage').value = '手机上按钮被挡住了'; document.querySelector('#fbCategory').value = 'ui'; return true; })()`);
  await B.click('[data-act="feedback-submit"]');
  check('提交后提示已发送', await waitFor(B, `/反馈已发送/.test(document.getElementById('toast').innerText)`), await B.body());
  await sleep(300);
  const list = await api('/api/v1/admin/feedback', { token: boss.token });
  check('服务器收到反馈且带日志', list.status === 200 && list.json.total === 1 && list.json.unread === 1, JSON.stringify(list.json));
  const detail = await api('/api/v1/admin/feedback/' + list.json.items[0].id, { token: boss.token });
  check('自动附带页面切换日志', /页面：/.test(detail.json.feedback.logs || ''), (detail.json.feedback.logs || '').slice(0, 300));

  await A.click('[data-tab="me"]');
  await sleep(400);
  await A.click('[data-act="open-admin"]');
  await waitFor(A, `!!document.querySelector('#view .invite-code')`);
  check('管理员整页能看到用户反馈块', await waitFor(A, `document.getElementById('view').innerText.includes('用户反馈') && document.getElementById('view').innerText.includes('手机上按钮被挡住了')`), await A.body());
  check('管理页显示反馈条数和未读数', (await A.body()).includes('1 条 · 未读 1'), await A.body());
  check('打开反馈详情时不是替换掉管理页', await A.evalJs(`document.getElementById('modal').classList.contains('hidden')`));
  await A.click('[data-act="admin-feedback-open"]');
  check('详情弹窗显示完整描述和日志', await waitFor(A, `document.getElementById('modal').innerText.includes('手机上按钮被挡住了') && document.getElementById('modal').innerText.includes('最近运行日志') && document.getElementById('modal').innerText.includes('页面：')`), '');
  await A.shot('feedback-admin-detail.png');
  await A.click('[data-act="admin-feedback-status"]');
  check('标记已处理后关闭弹窗并刷新管理页', await waitFor(A, `document.getElementById('modal').classList.contains('hidden') && document.getElementById('view').innerText.includes('已处理')`), await A.body());
  check('管理页仍是整页而不是弹窗', await A.evalJs(`!!document.querySelector('#view .invite-code')`));
  const after = await api('/api/v1/admin/feedback', { token: boss.token });
  check('服务器状态已变成 done', after.json.items[0].status === 'done' && after.json.unread === 0, JSON.stringify(after.json));

  check('两个页面都没有 JS 异常', A.errors.length === 0 && B.errors.length === 0, A.errors.concat(B.errors).join(' | '));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  chromes.forEach((c) => { try { c.kill(); } catch (e) {} });
  await sleep(800);
  profiles.forEach((p) => { try { fs.rmSync(p, { recursive: true, force: true }); } catch (e) {} });
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}