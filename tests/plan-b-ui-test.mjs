// 方案 B 界面回归：画板占位入口、账号安全占位入口、服务器状态弹窗、拖入文件。
// 跑法：node tests/plan-b-ui-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8761;
const CDP_PORT = 9261;
const APP = 'http://127.0.0.1:' + PORT + '/';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-planb-ui-'));
const PROFILE = path.join(os.tmpdir(), 'qb-planb-chrome-' + Date.now());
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

let chrome = null;
let ws = null;
try {
  await waitServer();
  const regRes = await fetch(APP.replace(/\/$/, '') + '/api/v1/auth/register', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'planb', password: 'planb12345', invite: 'TEST123' }),
  });
  const reg = await regRes.json();
  if (!reg.ok || !reg.token) throw new Error('register failed: ' + JSON.stringify(reg));

  chrome = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=' + CDP_PORT, '--remote-allow-origins=*',
    '--user-data-dir=' + PROFILE, '--window-size=1280,900', APP,
  ], { stdio: 'ignore' });
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + CDP_PORT + '/json/list')).json();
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
  const waitFor = async (expr, timeout = 9000) => {
    const start = Date.now();
    while (Date.now() - start < timeout) {
      try { if (await evalJs(expr)) return true; } catch (e) {}
      await sleep(200);
    }
    return false;
  };
  const click = (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`);
  const modalText = () => evalJs('document.getElementById("modal").innerText');
  const modalHidden = () => evalJs('document.getElementById("modal").classList.contains("hidden")');

  await send('Page.enable');
  await send('Runtime.enable');
  await waitFor('!!document.querySelector("#view .top")');
  await evalJs(`localStorage.setItem('qb.auth', ${JSON.stringify(JSON.stringify({ token: reg.token, user: reg.user }))})`);
  await send('Page.reload');
  await waitFor('!!document.querySelector("#view .top") && !document.getElementById("tabs").classList.contains("hidden")');
  await sleep(500);

  // 1. 资料页：画板占位入口
  check('资料页有画板入口', await evalJs(`!!document.querySelector('[data-act="open-board-placeholder"]')`));
  await click('[data-act="open-board-placeholder"]');
  check('点画板出现功能暂未实现', await waitFor(`!document.getElementById('modal').classList.contains('hidden') && /功能暂未实现/.test(document.getElementById('modal').innerText)`), await modalText());
  await click('#modal [data-act="close-modal"]');
  check('关闭占位弹窗', await waitFor(`document.getElementById('modal').classList.contains('hidden')`));

  // 2. 拖入文件
  check('默认隐藏拖入悬浮层', await evalJs(`!!document.getElementById('dropOverlay') && document.getElementById('dropOverlay').classList.contains('hidden')`));
  await evalJs(`(() => {
    const dt = new DataTransfer();
    dt.items.add(new File(['拖入测试资料内容'], '拖入测试.txt', { type: 'text/plain' }));
    window.__planbDt = dt;
    window.dispatchEvent(new DragEvent('dragenter', { bubbles: true, cancelable: true, dataTransfer: dt }));
    return true;
  })()`);
  check('拖入文件时显示悬浮层', await waitFor(`!document.getElementById('dropOverlay').classList.contains('hidden') && /松开即可导入资料/.test(document.getElementById('dropOverlay').innerText)`), await evalJs('document.getElementById("dropOverlay").className'));
  await evalJs(`(() => {
    const dt = window.__planbDt;
    window.dispatchEvent(new DragEvent('dragover', { bubbles: true, cancelable: true, dataTransfer: dt }));
    window.dispatchEvent(new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: dt }));
    return true;
  })()`);
  check('拖入后悬浮层隐藏', await waitFor(`document.getElementById('dropOverlay').classList.contains('hidden')`));
  check('拖入的文件进入资料列表', await waitFor(`/拖入测试/.test(document.getElementById('view').innerText)`, 12000), (await evalJs('document.getElementById("view").innerText')).slice(0, 300));

  // 3. 我的页：服务器状态
  await evalJs(`document.querySelector('#tabs [data-tab="me"]').click()`);
  await sleep(450);
  check('我的页有服务器状态入口', await evalJs(`!!document.querySelector('[data-act="open-server-status"]')`));
  await click('[data-act="open-server-status"]');
  check('服务器状态显示在线', await waitFor(`!document.getElementById('modal').classList.contains('hidden') && /服务器状态/.test(document.getElementById('modal').innerText) && /在线/.test(document.getElementById('modal').innerText)`), await modalText());
  await click('#modal [data-act="server-status-refresh"]');
  check('重新检查仍显示在线', await waitFor(`/在线/.test(document.getElementById('modal').innerText) && /重新检查/.test(document.getElementById('modal').innerText)`), await modalText());
  await click('#modal [data-act="close-modal"]');
  check('关闭服务器状态弹窗', await waitFor(`document.getElementById('modal').classList.contains('hidden')`));

  // 4. 账号设置：登录设备 / 多步认证占位入口
  await click('.me-card[data-act="open-account-settings"]');
  await waitFor(`/账号设置/.test(document.getElementById('view').innerText)`);
  check('账号设置有登录设备和多步认证入口',
    await evalJs(`!!document.querySelector('[data-act="open-devices-placeholder"]') && !!document.querySelector('[data-act="open-mfa-placeholder"]') && /账号安全/.test(document.getElementById('view').innerText)`));
  await click('[data-act="open-devices-placeholder"]');
  check('点登录设备出现功能暂未实现', await waitFor(`!document.getElementById('modal').classList.contains('hidden') && /功能暂未实现/.test(document.getElementById('modal').innerText) && /登录设备/.test(document.getElementById('modal').innerText)`), await modalText());
  await click('#modal [data-act="close-modal"]');
  check('关闭后仍留在账号设置', await waitFor(`document.getElementById('modal').classList.contains('hidden') && /账号设置/.test(document.getElementById('view').innerText)`));
  await click('[data-act="open-mfa-placeholder"]');
  check('点多步认证出现功能暂未实现', await waitFor(`!document.getElementById('modal').classList.contains('hidden') && /功能暂未实现/.test(document.getElementById('modal').innerText) && /多步认证/.test(document.getElementById('modal').innerText)`), await modalText());
  await click('#modal [data-act="close-modal"]');

  check('页面无运行时异常', errors.length === 0, errors.join(' | '));
  const failed = checks.filter((c) => !c[1]);
  if (failed.length) throw new Error(failed.length + ' checks failed');
  console.log('\nALL PASS (' + checks.length + ')');
} catch (e) {
  console.error('TEST ERROR:', e && e.stack || e);
  process.exitCode = 1;
} finally {
  try { if (ws) ws.close(); } catch (e) {}
  try { if (chrome) chrome.kill(); } catch (e) {}
  try { server.kill(); } catch (e) {}
  await sleep(300);
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  try { fs.rmSync(PROFILE, { recursive: true, force: true }); } catch (e) {}
}