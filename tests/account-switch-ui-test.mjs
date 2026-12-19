// 切换账号整页回归：本机保存多个账号、免密切换、刷新后保持当前账号、管理移除、退出登录移除凭据。
// 跑法：node tests/account-switch-ui-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8751;
const APP = 'http://127.0.0.1:' + PORT + '/';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-switch-ui-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_HOST: '127.0.0.1', QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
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

let chrome = null;
let profile = '';
let ws = null;
try {
  await waitServer();
  profile = path.join(outDir, 'chrome-switch-' + Date.now());
  chrome = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=9254', '--remote-allow-origins=*',
    '--user-data-dir=' + profile, '--window-size=1280,900', APP,
  ], { stdio: 'ignore' });
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:9254/json/list')).json();
      page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) break;
    } catch (e) {}
    await sleep(200);
  }
  if (!page) throw new Error('Chrome CDP page not found');
  ws = new WebSocket(page.webSocketDebuggerUrl);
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
  const waitFor = async (expr, timeout = 10000) => {
    const start = Date.now();
    while (Date.now() - start < timeout) {
      try { if (await evalJs(expr)) return true; } catch (e) {}
      await sleep(200);
    }
    return false;
  };
  const click = async (sel) => {
    await evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) throw new Error('missing ${sel}'); el.click(); return true; })()`);
  };
  const body = () => evalJs('document.body.innerText');
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false });
  await waitFor('!!document.querySelector("#view .top")');

  const uiRegister = async (name) => {
    await evalJs(`(() => {
      document.querySelector('[data-act="auth-mode"][data-mode="register"]').click();
      const n = document.getElementById('authName'); n.value = ${JSON.stringify(name)}; n.dispatchEvent(new Event('input', { bubbles: true }));
      const p = document.getElementById('authPassword'); p.value = 'Pass12345'; p.dispatchEvent(new Event('input', { bubbles: true }));
      const p2 = document.getElementById('authPassword2'); p2.value = 'Pass12345'; p2.dispatchEvent(new Event('input', { bubbles: true }));
      const inv = document.getElementById('authInvite'); inv.value = 'TEST123'; inv.dispatchEvent(new Event('input', { bubbles: true }));
      document.querySelector('[data-act="auth-submit"]').click();
      return true;
    })()`);
  };

  // 注册第一个账号 acc1：我的 → 账号设置 → 切换账号 → 添加或注册新账号
  await click('#tabs [data-tab="me"]');
  await sleep(300);
  await click('[data-act="open-account-settings"]');
  await sleep(300);
  await click('[data-act="open-account-switch"]');
  await waitFor('!!document.querySelector(".switch-top")');
  await click('[data-act="account-switch-add"]');
  await waitFor('!!document.getElementById("authName")');
  await uiRegister('acc1');
  check('注册 acc1 后进入主界面', await waitFor(`!document.body.classList.contains('auth-mode') && !!document.querySelector('[data-tab="files"]')`));

  await click('#tabs [data-tab="me"]');
  await sleep(400);
  await click('[data-act="open-account-settings"]');
  await sleep(300);
  check('账号设置页有切换账号入口', (await body()).includes('切换账号'));
  await click('[data-act="open-account-switch"]');
  await waitFor('!!document.querySelector(".switch-top")');
  let text = await body();
  check('切换账号是整页而不是弹窗', await evalJs(`!!document.querySelector('.switch-top') && document.getElementById('modal').classList.contains('hidden')`));
  check('切换页列出当前账号 acc1', text.includes('acc1') && text.includes('添加或注册新账号'));
  check('当前账号带勾选标记', await evalJs(`(() => { const row = document.querySelector('.account-row.current'); return !!row && row.innerText.includes('acc1') && !!row.querySelector('.account-check'); })()`));

  // 通过切换页添加第二个账号 acc2
  await click('[data-act="account-switch-add"]');
  await waitFor('!!document.getElementById("authName")');
  check('从切换页进登录页有左上角返回', await evalJs(`!!document.querySelector('[data-act="auth-back"]') && document.body.innerText.includes('登录或注册')`));
  await click('[data-act="auth-back"]');
  await waitFor('!!document.querySelector(".switch-top") && !document.querySelector(".auth-wrap")');
  check('返回后回到切换账号页', (await body()).includes('切换账号') && (await body()).includes('添加或注册新账号'));
  await click('[data-act="account-switch-add"]');
  await waitFor('!!document.getElementById("authName")');
  await uiRegister('acc2');
  check('注册 acc2 后进入主界面', await waitFor(`!document.body.classList.contains('auth-mode') && !!document.querySelector('[data-tab="files"]')`));
  const savedAfterTwo = await evalJs(`JSON.parse(localStorage.getItem('qb.accounts.v1') || '[]').map(x => x.name)`);
  check('本机保存两个账号的登录态', Array.isArray(savedAfterTwo) && savedAfterTwo.length === 2 && savedAfterTwo.includes('acc1') && savedAfterTwo.includes('acc2'), JSON.stringify(savedAfterTwo));

  await click('#tabs [data-tab="me"]');
  await sleep(400);
  await click('[data-act="open-account-settings"]');
  await sleep(300);
  await click('[data-act="open-account-switch"]');
  await waitFor('!!document.querySelector(".account-row")');
  check('切换页同时列出 acc1 和 acc2', (await body()).includes('acc1') && (await body()).includes('acc2'));
  check('当前账号是 acc2', await evalJs(`document.querySelector('.account-row.current').innerText.includes('acc2')`));

  // 点 acc1 免密切换
  await evalJs(`(() => { const row = Array.from(document.querySelectorAll('.account-row[data-act="account-switch-pick"]')).find(r => r.innerText.includes('acc1')); if (!row) throw new Error('acc1 row missing'); row.click(); return true; })()`);
  check('免密切换到 acc1 后进入主界面', await waitFor(`!document.body.classList.contains('auth-mode') && document.getElementById('sideUserName').innerText === 'acc1'`, 12000));
  const authAfterSwitch = await evalJs(`JSON.parse(localStorage.getItem('qb.auth') || 'null')`);
  check('当前登录态已变成 acc1', authAfterSwitch && authAfterSwitch.user && authAfterSwitch.user.name === 'acc1');

  // 刷新后保持 acc1
  await send('Page.reload');
  await waitFor(`!document.body.classList.contains('auth-mode') && !!document.querySelector('[data-tab="files"]')`, 12000);
  await sleep(500);
  check('刷新后仍保持 acc1 登录', (await evalJs(`document.getElementById('sideUserName').innerText`)) === 'acc1');

  // 管理里移除 acc2
  await click('#tabs [data-tab="me"]');
  await sleep(400);
  await click('[data-act="open-account-settings"]');
  await sleep(300);
  await click('[data-act="open-account-switch"]');
  await waitFor('!!document.querySelector(".account-row")');
  await click('[data-act="account-switch-manage"]');
  check('管理模式显示移除按钮', await evalJs(`!!document.querySelector('[data-act="account-switch-remove"]')`));
  await send('Page.captureScreenshot', { format: 'png' }).then((r) => fs.writeFileSync(path.join(outDir, 'account-switch.png'), Buffer.from(r.data, 'base64')));
  await evalJs(`window.confirm = () => true; (() => { const btn = Array.from(document.querySelectorAll('[data-act="account-switch-remove"]')).find(b => b.closest('.account-row').innerText.includes('acc2')); if (!btn) throw new Error('acc2 remove missing'); btn.click(); return true; })()`);
  await waitFor(`!document.body.innerText.includes('acc2')`);
  const left = await evalJs(`JSON.parse(localStorage.getItem('qb.accounts.v1') || '[]').map(x => x.name)`);
  check('移除 acc2 后只保留 acc1', Array.isArray(left) && left.length === 1 && left[0] === 'acc1', JSON.stringify(left));

  // 当前账号详情页退出登录，会移除当前账号凭据
  await evalJs(`(() => { const row = document.querySelector('.account-row.current[data-act="account-detail"]'); if (!row) throw new Error('account detail row missing'); row.click(); return true; })()`);
  await waitFor('!!document.querySelector("[data-act=\\"logout\\"]")');
  check('进入当前账号详情页', (await body()).includes('账号详情') && await evalJs(`!!document.querySelector('[data-act="account-detail-back"]')`));
  await click('[data-act="logout"]');
  await waitFor('!!document.querySelector("[data-act=\\"logout-confirm\\"]")');
  await click('[data-act="logout-confirm"]');
  await waitFor(`document.body.innerText.includes('本机模式') || document.getElementById('sideUserName').innerText === '本机'`, 10000);
  const afterLogout = await evalJs(`({ accounts: JSON.parse(localStorage.getItem('qb.accounts.v1') || '[]').length, auth: localStorage.getItem('qb.auth') })`);
  check('退出登录后清除当前账号保存的凭据', afterLogout.accounts === 0 && !afterLogout.auth, JSON.stringify(afterLogout));

  // 手机宽度无横向溢出
  await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 1, mobile: true });
  await click('#tabs [data-tab="me"]');
  await sleep(300);
  const overflow = await evalJs(`document.documentElement.scrollWidth - document.documentElement.clientWidth`);
  check('390px 「我的」页无横向溢出', overflow <= 1, String(overflow));
  check('页面无 JS 异常', errors.length === 0, errors.join('\n').slice(0, 300));
} catch (e) {
  check('测试执行异常', false, String(e && e.stack || e));
} finally {
  try { if (ws) ws.close(); } catch (e) {}
  try { if (chrome) chrome.kill(); } catch (e) {}
  try { server.kill(); } catch (e) {}
  await sleep(400);
  for (let i = 0; i < 5; i++) {
    try { fs.rmSync(profile, { recursive: true, force: true }); break; } catch (e) { await sleep(250); }
  }
}

const passed = checks.filter((c) => c[1]).length;
console.log('\n' + passed + '/' + checks.length + ' passed');
process.exit(passed === checks.length ? 0 : 1);