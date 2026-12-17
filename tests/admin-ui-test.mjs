// 管理面板的界面端到端：管理员能看到「我的 → 管理」，改角色和邀请码；成员看不到入口。
// 跑法：node tests/admin-ui-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8745;
const APP = 'http://127.0.0.1:' + PORT + '/';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-admin-ui-'));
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
  const r = await fetch(APP.replace(/\/$/, '') + p, {
    method: opt.method || 'GET',
    headers,
    body: opt.body == null ? undefined : JSON.stringify(opt.body),
  });
  const text = await r.text();
  let j = null;
  try { j = JSON.parse(text); } catch (e) {}
  return { status: r.status, json: j, text: text };
}

const chromes = [];
const profiles = [];
async function openPage(tag, cdpPort, width, height) {
  const profile = path.join(outDir, 'chrome-admin-' + tag + '-' + Date.now());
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
    if (msg.error) p.reject(new Error(msg.error.message));
    else p.resolve(msg.result);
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
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: width < 600 });
  for (let i = 0; i < 50; i++) {
    if (await evalJs('!!document.querySelector("#view .top")').catch(() => false)) break;
    await sleep(200);
  }
  await sleep(300);
  return {
    tag, evalJs, errors,
    setSize: (w, h) => send('Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: 1, mobile: w < 600 }),
    reload: () => send('Page.reload'),
    body: () => evalJs('document.body.innerText'),
    click: (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`),
    shot: async (name) => {
      const r = await send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64'));
    },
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

async function waitAttr(p, sel, attr, value, timeout = 8000) {
  return waitFor(p, `(() => { const el = document.querySelector(${JSON.stringify(sel)}); return !!el && el.getAttribute(${JSON.stringify(attr)}) === ${JSON.stringify(value)}; })()`, timeout);
}

let A = null;
let B = null;
try {
  await waitServer();

  // 先在接口层建好账号：注册一律是 member，再用 CLI 把 boss 提升为管理员
  const bossReg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'boss', password: 'boss12345', invite: 'TEST123' } });
  const amyReg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'amy', password: 'amy12345', invite: 'TEST123' } });
  const boss = bossReg.json || {};
  const amy = amyReg.json || {};
  check('注册一律是普通成员', boss.user && boss.user.role === 'member' && amy.user && amy.user.role === 'member', JSON.stringify([boss.user, amy.user]));
  const promote = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'role', 'boss', 'admin'], { encoding: 'utf8' });
  check('CLI 能把账号提升为管理员', promote.status === 0 && /admin/.test(promote.stdout || ''), (promote.stdout || promote.stderr).slice(0, 160));
  if (boss.user) boss.user.role = 'admin';

  A = await openPage('a', 9251, 1280, 900);
  B = await openPage('b', 9252, 1280, 900);
  await A.login(boss.token, boss.user);
  await B.login(amy.token, amy.user);

  await A.click('[data-tab="me"]');
  await sleep(500);
  let text = await A.body();
  check('管理员「我的」有管理入口', text.includes('管理') && text.includes('账号角色、群组邀请码'), text.slice(0, 400));
  check('管理员身份显示在账号行', text.includes('管理员'), text.slice(0, 300));

  await B.click('[data-tab="me"]');
  await sleep(500);
  const bText = await B.body();
  check('成员「我的」看不到管理入口', !bText.includes('账号角色、群组邀请码') && !(await B.evalJs('!!document.querySelector(\'[data-act="open-admin"]\')')), bText.slice(0, 400));

  await A.click('[data-act="open-admin"]');
  check('管理是整页打开而不是弹窗', await waitFor(A, `!!document.querySelector('#view .invite-code') && document.getElementById('modal').classList.contains('hidden') && document.body.innerText.includes('群组邀请码')`));
  await sleep(400);
  check('管理页有返回「我的」按钮且底部标签保持选中', await A.evalJs(`!!document.querySelector('[data-act="admin-back"]') && document.querySelector('#tabs [data-tab="me"]').classList.contains('on')`));
  check('返回按钮位于子页面左上角', await A.evalJs(`(() => { const b = document.querySelector('.switch-top [data-act="admin-back"]'); const h = document.querySelector('.switch-top h1'); return !!b && !!h && b.parentElement.classList.contains('switch-top') && b.parentElement.firstElementChild === b && b.getBoundingClientRect().right <= h.getBoundingClientRect().left; })()`));
  text = await A.body();
  check('面板列出两个账号', text.includes('boss') && text.includes('amy') && text.includes('2 个 · 管理员 1 个'), text.slice(0, 600));
  check('面板显示当前邀请码', text.includes('TEST123'), text.slice(0, 600));
  check('面板有邀请码开关的两个选项', await A.evalJs(`document.querySelectorAll('[data-act="admin-invite-required"]').length === 2`));
  check('自己那一行的换角色按钮是禁用的', await A.evalJs(`(() => { const b = document.querySelector('[data-act="admin-set-role"][data-id="u1"]'); return !!b && b.disabled; })()`));
  await A.shot('admin-panel.png');

  // 系统返回键：管理页必须由页面接管并回到「我的」，不能退出程序
  check('管理页系统返回被页面接管', await A.evalJs(`window.__qbBack() === true`));
  await sleep(300);
  check('系统返回后回到「我的」页', await A.evalJs(`document.getElementById('view').innerText.includes('账号角色、群组邀请码') && !document.querySelector('#view .invite-code')`));
  await A.click('[data-act="open-admin"]');
  await waitFor(A, `!!document.querySelector('#view .invite-code')`);
  await sleep(300);

  // 换一个邀请码
  await A.click('[data-act="admin-invite-new"]');
  check('换码后面板显示新码', await waitFor(A, `(() => { const c = document.querySelector('.invite-code code'); return !!c && c.textContent.trim() !== 'TEST123' && c.textContent.trim().length >= 4; })()`));
  let state = await api('/api/v1/admin/state', { token: boss.token });
  const newCode = state.json && state.json.invite && state.json.invite.code || '';
  check('新码同步到服务器', !!newCode && newCode !== 'TEST123', newCode);

  // 关掉邀请码
  await A.click('[data-act="admin-invite-required"][data-on="0"]');
  check('开关切到「不用填」', await waitAttr(A, '[data-act="admin-invite-required"][data-on="0"]', 'class', 'on'), '');
  await sleep(600);
  state = await api('/api/v1/admin/state', { token: boss.token });
  check('服务器上的 required 已关', state.json && state.json.invite.required === false, JSON.stringify(state.json && state.json.invite));
  const freeReg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'carl', password: 'carl12345' } });
  check('关掉后新账号不用邀请码就能注册', freeReg.status === 200, freeReg.status + ' ' + freeReg.text.slice(0, 120));

  // 把 amy 提成管理员
  await A.click('[data-act="admin-set-role"][data-id="u2"]');
  check('面板里 amy 变成管理员', await waitFor(A, `(() => { const r = Array.prototype.find.call(document.querySelectorAll('.admin-row'), (x) => x.innerText.includes('amy')); return !!r && r.innerText.includes('取消管理员'); })()`));
  await sleep(400);
  state = await api('/api/v1/admin/state', { token: boss.token });
  check('服务器上管理员变成 2 个', state.json && state.json.admins === 2, JSON.stringify(state.json && state.json.admins));

  await B.reload();
  await sleep(1800);
  await B.click('[data-tab="me"]');
  await sleep(500);
  check('刷新后新管理员也看到入口', await B.evalJs(`!!document.querySelector('[data-act="open-admin"]')`));
  await B.click('[data-act="open-admin"]');
  check('新管理员能打开面板', await waitFor(B, `!!document.querySelector('.invite-code')`));
  await B.shot('admin-panel-member.png');

  // 收回 amy 的管理员（A 仍停在管理页）
  if (!(await A.evalJs(`!!document.querySelector('#view .invite-code')`))) {
    await A.click('[data-act="open-admin"]');
    await waitFor(A, `!!document.querySelector('#view .invite-code')`);
    await sleep(300);
  }
  await A.click('[data-act="admin-set-role"][data-id="u2"]');
  await sleep(1200);
  state = await api('/api/v1/admin/state', { token: boss.token });
  check('收回后只剩 1 个管理员', state.json && state.json.admins === 1, JSON.stringify(state.json && state.json.admins));
  await B.reload();
  await sleep(1800);
  await B.click('[data-tab="me"]');
  await sleep(500);
  check('降级后入口消失', !(await B.evalJs(`!!document.querySelector('[data-act="open-admin"]')`)));

  // 手机宽度：A 此时在管理页，先返回「我的」再进一次，顺便验证返回按钮
  await A.setSize(390, 844);
  await sleep(500);
  await A.click('[data-act="admin-back"]');
  await sleep(500);
  check('返回按钮回到「我的」页', await A.evalJs(`document.getElementById('view').innerText.includes('账号角色、群组邀请码') && !document.querySelector('#view .invite-code')`));
  await A.click('[data-act="open-admin"]');
  await waitFor(A, `!!document.querySelector('#view .invite-code')`);
  await sleep(700);
  const overflow = await A.evalJs('document.documentElement.scrollWidth - window.innerWidth');
  check('390px 管理页无横向溢出', overflow <= 1, String(overflow));
  await A.shot('admin-panel-mobile.png');

  // 深色主题看一眼
  await A.click('[data-act="admin-back"]');
  await sleep(300);
  await A.click('[data-tab="me"]');
  await sleep(300);
  await A.evalJs(`document.querySelector('[data-act="set-theme"][data-theme="dark"]').click()`);
  await sleep(300);
  await A.click('[data-act="open-admin"]');
  await waitFor(A, `!!document.querySelector('#view .invite-code')`);
  await sleep(500);
  await A.shot('admin-panel-dark.png');

  // 权限被收回（用 CLI 模拟别的管理员改了这个账号）：再点入口要自动降级，回到「我的」，入口消失
  await A.click('[data-act="admin-back"]');
  await sleep(400);
  spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'role', 'boss', 'member'], { encoding: 'utf8' });
  await A.click('[data-act="open-admin"]');
  check('被降级后打开管理页会提示并收掉入口',
    await waitFor(A, `/不是管理员/.test(document.getElementById('toast').innerText) && !document.querySelector('[data-act="open-admin"]') && document.getElementById('view').innerText.includes('我的')`),
    await A.body());

  check('两个页面都没有 JS 异常', A.errors.length === 0 && B.errors.length === 0, A.errors.concat(B.errors).join(' | '));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  chromes.forEach((c) => { try { c.kill(); } catch (e) {} });
  await sleep(800);   // 等 Chrome 退出再删 profile，否则 Windows 会留下删不掉的目录
  profiles.forEach((p) => { try { fs.rmSync(p, { recursive: true, force: true }); } catch (e) {} });
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}